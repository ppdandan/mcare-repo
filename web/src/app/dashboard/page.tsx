"use client";

import React, { useEffect, useState, useCallback, useMemo } from "react";
import Link from "next/link";
import { registeredPatients } from "@/lib/registered-patients";
import { createClient } from "@/lib/supabase/client";
import type { AppointmentWithDetails } from "@m-care/shared";
import { formatManilaDateTime } from "@m-care/shared";
import Icon, { type IconName } from "@/components/Icon";
import { userFacingErrorMessage } from "@m-care/shared";

export default function DashboardOverviewPage() {
  const [appointments, setAppointments] = useState<AppointmentWithDetails[]>([]);
  const [patientCount, setPatientCount] = useState<number | null>(null);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState<string | null>(null);

  const supabase = useMemo(() => createClient(), []);

  const fetchOverviewData = useCallback(async () => {
    setLoadError(null);
    try {
      const [apptRes, patRes] = await Promise.all([
        supabase
          .from("appointments")
          .select(`
            *,
            patient:patients (
              *,
              profile:profiles (*)
            ),
            doctor:doctors (
              *,
              profile:profiles (*)
            ),
            service:services (*)
          `)
          .order("start_time", { ascending: true }),
        registeredPatients(supabase, { head: true }),
      ]);

      if (apptRes.error) throw apptRes.error;
      setAppointments((apptRes.data ?? []) as unknown as AppointmentWithDetails[]);
      if (patRes.error) throw patRes.error;
      setPatientCount(patRes.count);
    } catch (err) {
      console.error("Error loading dashboard overview:", err);
      setLoadError(userFacingErrorMessage(err, "We couldn’t load the clinic overview."));
    } finally {
      setLoading(false);
    }
  }, [supabase]);

  useEffect(() => {
    fetchOverviewData();

    // Realtime channel
    const channel = supabase
      .channel("dashboard_overview_realtime")
      .on(
        "postgres_changes",
        { event: "*", schema: "public", table: "appointments" },
        () => fetchOverviewData()
      )
      .subscribe();

    return () => {
      supabase.removeChannel(channel);
    };
  }, [fetchOverviewData, supabase]);

  // Metrics computed using Asia/Manila clinic local time (UTC+8)
  const todayStr = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Manila",
  }).format(new Date());

  const pendingAppointments = appointments.filter((a) => a.status === "pending");
  const approvedAppointments = appointments.filter((a) => a.status === "approved");
  const todayAppointments = appointments.filter((a) => {
    if (!a.start_time) return false;
    const apptDate = new Intl.DateTimeFormat("en-CA", {
      timeZone: "Asia/Manila",
    }).format(new Date(a.start_time));
    return apptDate === todayStr && a.status !== "cancelled" && a.status !== "no_show";
  });

  const clinicDate = new Intl.DateTimeFormat("en-PH", {
    timeZone: "Asia/Manila", weekday: "long", month: "long", day: "numeric", year: "numeric",
  }).format(new Date());
  const count = (value: number | null) => loading ? "…" : loadError || value == null ? "—" : value;
  const metricCards: { label: string; value: number | null; icon: IconName; detail: string; accent: string; href: string }[] = [
    { label: "Pending requests", value: pendingAppointments.length, icon: "clock", detail: "Awaiting review", accent: "amber", href: "/dashboard/appointments" },
    { label: "Confirmed bookings", value: approvedAppointments.length, icon: "check-circle", detail: "Approved appointments", accent: "green", href: "/dashboard/appointments" },
    { label: "Scheduled today", value: todayAppointments.length, icon: "calendar", detail: "Today's clinic visits", accent: "plum", href: "/dashboard/appointments" },
    { label: "Registered patients", value: patientCount, icon: "users", detail: "Active patient accounts", accent: "plum", href: "/dashboard/patients" },
  ];

  return (
    <div className="overview-page space-y-7">
      <section className="overview-welcome">
        <div className="overview-welcome-content">
          <p className="overview-date"><Icon name="calendar" size={16} />{clinicDate}</p>
          <h2>Today's clinic overview.</h2>
          <p>Review incoming appointments and keep the day's care on track.</p>
          <Link href="/dashboard/appointments" className="overview-hero-action">Open appointments <Icon name="chevron-right" size={18} /></Link>
        </div>
        <div className="overview-hero-aside">
          <span className="overview-hero-icon"><Icon name="calendar" size={24} /></span>
          <span className="overview-hero-number">{count(todayAppointments.length)}</span>
          <span className="overview-hero-label">Visits on today's schedule</span>
          <Link href="/dashboard/schedules">Doctor schedules <Icon name="chevron-right" size={15} /></Link>
        </div>
      </section>

      <section aria-label="Clinic statistics" className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        {metricCards.map(metric => <Link key={metric.label} href={metric.href} className="overview-metric">
          <div className="overview-metric-header"><span className={`overview-metric-icon ${metric.accent}`}><Icon name={metric.icon} size={20} /></span><Icon name="chevron-right" size={17} className="overview-metric-arrow" /></div>
          <p className="overview-metric-value">{count(metric.value)}</p>
          <p className="overview-metric-label">{metric.label}</p>
          <p className="overview-metric-detail">{metric.detail}</p>
        </Link>)}
      </section>

      <section aria-label="Today's schedule" className="overview-panel">
        <header className="overview-panel-header"><div><h2>Today's appointments</h2><p>Scheduled visits in Manila time.</p></div><Link href="/dashboard/appointments" className="overview-panel-link">View calendar <Icon name="chevron-right" size={16} /></Link></header>
        {loading ? <p className="overview-empty">Loading appointments…</p> : loadError ? <p className="overview-empty">Schedule is unavailable.</p> : todayAppointments.length === 0 ? <div className="overview-empty"><span className="overview-empty-icon"><Icon name="calendar" size={23} /></span><strong>No visits scheduled for today.</strong><p>Upcoming appointments are available in the calendar.</p></div> : <div className="overview-schedule-list">
          {todayAppointments.slice(0, 5).map(appt => <Link href="/dashboard/appointments" className="overview-schedule-row" key={appt.id}>
            <span className="overview-schedule-time">{formatManilaDateTime(appt.start_time, { hour: "numeric", minute: "2-digit" })}</span>
            <span className="overview-schedule-person"><strong>{appt.patient?.profile?.full_name || "Patient"}</strong><small>{appt.service?.name || "Clinic consultation"}</small></span>
            <span className="overview-schedule-status">{appt.status.replaceAll("_", " ")}</span><Icon name="chevron-right" size={16} />
          </Link>)}
        </div>}
      </section>

      {/* Urgent Pending Triage Table */}
      <section className="overview-panel">
        <div className="overview-panel-header">
          <div>
            <h2 className="text-base font-bold text-base-content">
              Pending booking requests ({loading || loadError ? "—" : pendingAppointments.length})
            </h2>
            <p className="text-xs text-base-content/70 mt-0.5">
              Review incoming requests and confirm or reschedule visits.
            </p>
          </div>
          <Link
            href="/dashboard/appointments"
            className="overview-panel-link"
          >
            View all requests <Icon name="chevron-right" size={16} />
          </Link>
        </div>

        {loadError && <div role="alert" className="alert alert-error m-4"><span>{loadError}</span><button className="btn btn-outline btn-sm" onClick={() => { setLoading(true); void fetchOverviewData(); }}>Retry</button></div>}
        <div className="overflow-x-auto">
          <table className="w-full text-left border-collapse text-xs">
            <thead>
              <tr className="bg-base-200/75 border-b border-base-300 text-base-content/60 font-bold uppercase tracking-wider text-xs">
                <th className="py-3 px-4">Patient Name</th>
                <th className="py-3 px-4">Service</th>
                <th className="py-3 px-4">Doctor & Room</th>
                <th className="py-3 px-4">Requested Date/Time</th>
                <th className="py-3 px-4">Patient Notes</th>
                <th className="py-3 px-4 text-right">Review</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-base-300">
              {loading ? (
                <tr><td colSpan={6} className="text-center py-10 text-base-content/60">Loading booking requests…</td></tr>
              ) : loadError ? (
                <tr><td colSpan={6} className="text-center py-10 text-base-content/60">Booking requests are unavailable.</td></tr>
              ) : pendingAppointments.length === 0 ? (
                <tr>
                  <td colSpan={6} className="text-center py-10 text-base-content/60">
                    No pending booking requests. All caught up.
                  </td>
                </tr>
              ) : (
                pendingAppointments.map((appt) => (
                  <tr key={appt.id} className="hover:bg-amber-50/30 transition">
                    <td className="py-3.5 px-4 font-bold text-base-content">
                      {appt.patient?.profile?.full_name}
                      <span className="block text-xs text-base-content/60 font-normal">
                        Phone: {appt.patient?.profile?.phone || "Not provided"}
                      </span>
                    </td>
                    <td className="py-3.5 px-4 font-semibold text-base-content">
                      {appt.service?.name}
                    </td>
                    <td className="py-3.5 px-4 text-base-content">
                      {appt.doctor?.profile?.full_name}
                      <span className="block text-xs text-base-content/60">
                        Room: {appt.doctor?.room || "Not assigned"}
                      </span>
                    </td>
                    <td className="py-3.5 px-4 font-semibold text-primary">
                      {formatManilaDateTime(appt.start_time, {
                        weekday: "short", month: "short", day: "numeric", hour: "numeric", minute: "2-digit",
                      })}
                    </td>
                    <td className="py-3.5 px-4 max-w-xs truncate text-base-content/70">
                      {appt.notes || "—"}
                    </td>
                    <td className="py-3.5 px-4 text-right">
                      <Link href="/dashboard/appointments" className="btn btn-primary btn-sm">Review request</Link>
                    </td>
                  </tr>
                ))
              )}
            </tbody>
          </table>
        </div>
      </section>
    </div>
  );
}
