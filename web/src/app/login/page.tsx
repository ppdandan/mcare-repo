"use client";

import React, { useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { useRouter } from "next/navigation";
import { userFacingErrorMessage } from "@m-care/shared";
import Button from "@/components/ui/Button";
import Icon from "@/components/Icon";
import { ErrorState } from "@/components/ui/AsyncStates";
import StatusAlert from "@/components/ui/StatusAlert";
import TextField from "@/components/ui/TextField";

type LoginMode = "password" | "otp";

function LoginForm() {
  const [mode, setMode] = useState<LoginMode>("password");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [otpCode, setOtpCode] = useState("");
  const [otpSent, setOtpSent] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [success, setSuccess] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const router = useRouter();
  const supabase = createClient();

  const verifyRoleAndRedirect = async (userId: string) => {
    const { data: profile, error: profileError } = await supabase
      .from("profiles")
      .select("role, full_name")
      .eq("id", userId)
      .single();

    if (profileError || !profile) {
      throw new Error("Unable to retrieve your profile. Please contact the clinic.");
    }

    if (profile.role === "patient") {
      const { error: signOutError } = await supabase.auth.signOut();
      if (signOutError) throw signOutError;
      setSuccess("This website is for clinic staff. Please use the M-Care mobile app. You have been signed out.");
      return;
    }

    router.push("/dashboard");
  };

  const handlePasswordLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setSuccess(null);
    setLoading(true);

    try {
      const { data, error: signInError } = await supabase.auth.signInWithPassword({
        email: email.trim().toLowerCase(),
        password,
      });

      if (signInError) throw signInError;
      if (data.user) {
        await verifyRoleAndRedirect(data.user.id);
      }
    } catch (err: unknown) {
      setError(userFacingErrorMessage(err, "We couldn’t sign you in. Check your details and try again."));
    } finally {
      setLoading(false);
    }
  };

  const handleSendOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    const cleanEmail = email.trim().toLowerCase();
    if (!cleanEmail) {
      setError("Please enter your email address.");
      return;
    }

    setError(null);
    setSuccess(null);
    setLoading(true);

    try {
      const { error: otpError } = await supabase.auth.signInWithOtp({
        email: cleanEmail,
        options: {
          shouldCreateUser: false,
        },
      });

      if (otpError) throw otpError;
      setOtpSent(true);
      setSuccess("A 6-digit OTP code has been sent to your email.");
    } catch (err: unknown) {
      setError(userFacingErrorMessage(err, "We couldn’t send a sign-in code. Check your email address and try again."));
    } finally {
      setLoading(false);
    }
  };

  const handleVerifyOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    const cleanEmail = email.trim().toLowerCase();
    const cleanOtp = otpCode.trim();

    if (!cleanEmail || !cleanOtp) {
      setError("Please enter both your email and the 6-digit OTP code.");
      return;
    }

    setError(null);
    setSuccess(null);
    setLoading(true);

    try {
      const { data, error: verifyError } = await supabase.auth.verifyOtp({
        email: cleanEmail,
        token: cleanOtp,
        type: "email",
      });

      if (verifyError) throw verifyError;
      if (data.user) {
        await verifyRoleAndRedirect(data.user.id);
      }
    } catch (err: unknown) {
      setError(userFacingErrorMessage(err, "We couldn’t verify that code. Request a new code and try again."));
    } finally {
      setLoading(false);
    }
  };

  return (
    <main className="staff-entry">
      <aside className="staff-entry-brand" aria-label="M-Care Clinic">
        <div className="staff-brand-lockup">
          <span className="staff-logo"><img src="/logo.png" width={50} height={58} alt="" /></span>
          <div><strong>M-Care.</strong><span>OB-GYNE &amp; ULTRASOUND</span></div>
        </div>
        <div className="staff-brand-content">
          <p className="staff-kicker">BALIBAGO, ANGELES CITY</p>
          <h2>Care for every<br className="hidden xl:block" /> chapter.</h2>
          <p>Patient care, appointments, and clinic operations, together in one secure workspace.</p>
          <div className="staff-brand-feature"><Icon name="shield-check" size={20} /><span>For authorized clinic staff</span></div>
        </div>
        <p className="staff-brand-note">M-Care Clinic Management System</p>
      </aside>
      <section className="staff-entry-form" aria-label="Staff login">
        <div className="staff-form-inner">
          <div className="staff-mobile-brand"><img src="/logo.png" width={39} height={45} alt="" /><strong>M-Care.</strong></div>
          <p className="staff-form-eyebrow"><Icon name="lock" size={15} /> Clinic staff access</p>
          <h1 className="staff-form-title">Welcome back.</h1>
          <p className="staff-form-intro">Sign in to manage your clinic workspace.</p>

        {/* Mode Tabs */}
        <div className="staff-login-tabs" role="group" aria-label="Sign-in method">
          <button
            type="button"
            aria-pressed={mode === "password"}
            onClick={() => {
              setMode("password");
              setError(null);
              setSuccess(null);
            }}
            className="staff-login-tab"
          >
            Password
          </button>
          <button
            type="button"
            aria-pressed={mode === "otp"}
            onClick={() => {
              setMode("otp");
              setError(null);
              setSuccess(null);
            }}
            className="staff-login-tab"
          >
            One-time code
          </button>
        </div>

        {error && <div className="mb-5"><ErrorState title="" description={error} /></div>}

        {success && <div className="mb-5"><StatusAlert variant="success">{success}</StatusAlert></div>}

        {/* Password Form */}
        {mode === "password" && (
          <form onSubmit={handlePasswordLogin} className="space-y-5">
            <TextField label="Email Address" type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value.trim())} />
            <TextField label="Password" type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
            <Button type="submit" loading={loading} fullWidth className="staff-submit">{loading ? "Signing in…" : "Sign in to M-Care"}</Button>
          </form>
        )}

        {/* OTP Form */}
        {mode === "otp" && (
          <form onSubmit={otpSent ? handleVerifyOtp : handleSendOtp} className="space-y-5">
            <TextField label="Email Address" type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value.trim())} />

            {otpSent && (
              <TextField label="6-Digit OTP Code" type="text" inputMode="numeric" maxLength={8} required value={otpCode} onChange={(e) => setOtpCode(e.target.value.trim())} className="text-center font-bold tracking-widest" />
            )}

            <Button type="submit" loading={loading} fullWidth className="staff-submit">
              {loading
                ? otpSent
                  ? "Verifying OTP..."
                  : "Sending Code..."
                : otpSent
                ? "Verify OTP & Sign In"
                : "Send One-Time Code"}
            </Button>

            {otpSent && (
              <div className="text-right">
                <Button
                  type="button"
                  onClick={handleSendOtp}
                  disabled={loading}
                  variant="outline"
                >
                  Resend OTP Code
                </Button>
              </div>
            )}
          </form>
        )}

          <div className="staff-entry-notice"><Icon name="info" size={17} /><p>Patient? Please use the M-Care mobile app to manage your visits and records.</p></div>
          <footer className="staff-entry-footer">
            <nav aria-label="Privacy and account information"><a href="/privacy">Privacy policy</a><a href="/delete-account">Request account deletion</a></nav>
            <p>Republic Act No. 10173 · Philippine Data Privacy Act of 2012</p>
          </footer>
        </div>
      </section>
    </main>
  );
}

export default function LoginPage() {
  return <LoginForm />;
}
