import Link from "next/link";
import Icon from "@/components/Icon";

export default function HomePage() {
  return (
    <main className="staff-entry">
      <section className="staff-entry-brand" aria-label="M-Care Clinic">
        <div className="staff-brand-lockup"><span className="staff-logo"><img src="/logo.png" width={50} height={58} alt="" /></span><div><strong>M-Care.</strong><span>OB-GYNE &amp; ULTRASOUND</span></div></div>
        <div className="staff-brand-content"><p className="staff-kicker">BALIBAGO, ANGELES CITY</p><h2>Care for every<br className="hidden xl:block" /> chapter.</h2><p>Supporting patients and clinic staff throughout every visit.</p></div>
        <p className="staff-brand-note">M-Care Clinic Management System</p>
      </section>
      <section className="staff-entry-form" aria-label="Clinic access">
        <div className="staff-form-inner">
          <div className="staff-mobile-brand"><img src="/logo.png" width={39} height={45} alt="" /><strong>M-Care.</strong></div>
          <p className="staff-form-eyebrow">M-Care clinic portal</p>
          <h1 className="staff-form-title">Welcome to M-Care.</h1>
          <p className="staff-form-intro">Clinic staff can sign in to manage appointments and patient care.</p>
          <Link href="/login" className="btn btn-primary staff-submit w-full">Staff sign in <Icon name="chevron-right" size={19} /></Link>
          <div className="staff-entry-notice"><Icon name="info" size={17} /><p>Patients use the M-Care mobile app to book appointments and view their information.</p></div>
          <footer className="staff-entry-footer"><nav aria-label="Clinic information"><Link href="/privacy">Privacy policy</Link><Link href="/delete-account">Request account deletion</Link></nav></footer>
        </div>
      </section>
    </main>
  );
}
