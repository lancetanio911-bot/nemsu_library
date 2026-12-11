# NEMSU Library Attendance Monitoring System

Two-part system for **North Eastern Mindanao State University – Lianga Campus** backed by Supabase:

1. **Web Admin & Registrar Dashboard (`web_admin/` — React + Vite)**
   - Admin/Registrar staff-only login.
   - **Live Mobile Scan Confirmations** via Supabase Realtime (`attendance_scan_queue`), with Confirm / Reject buttons and Auto-Confirm toggle.
   - **Patron Management (`FM-LIBS-001`)**: Encode students and faculty without per-patron passwords (Student ID, Last/First/Middle Name, Nickname, Gender, Department/Course, Year Level 1st–4th, Address, Cell No., Birth Date, Contact Person & Cell No., Email, Username, optional 1x1 photo).
   - **Barcode & QR ID Generator**: Generates Code 128 barcodes from **Student ID** (`student_number`) and QR codes from **Employee ID** (`employee_number`), with printable 85.6 × 54 mm ID cards.
   - **Attendance Logs & Public User's / Visitor Logbook (`FM-LIBS-011`)**: Track student/faculty visits plus walk-in visitors (`Name`, `Department/Affiliation`, `Purpose`, `Time-In`, `Time-Out`) with printable logbook.
   - **Monthly Statistical Report (`FM-LIBS-016`) & Charts**: Interactive Chart.js graphs (Daily Stacked Bar, Patron Share Doughnut, Department Comparison Bar) and the full weekly/monthly report table for `BEED`, `BSED-Science`, `BSES`, `BSBA-FM & BE`, `BSCS`, `BSHM`, `BSFI`, `BSMB`, `FACULTY`, and `VISITOR` with **No. of Enrollees**, **Daily Average**, **Percentage**, and **Rank**.

2. **Mobile Scanner App (`lib/main_mobile.dart` — Flutter)**
   - Restricted to library staff/admins.
   - Scans Student ID barcodes and Faculty QR codes (plus manual ID fallback) and sends them to the Web Admin Dashboard for confirmation.

## Supabase Setup
Run [supabase/setup_all.sql](supabase/setup_all.sql) in your Supabase SQL Editor (or run [20260415000000_departments_seed_and_visitor_logbook.sql](supabase/migrations/20260415000000_departments_seed_and_visitor_logbook.sql) if you already ran the earlier migrations).

## Running Locally
**Web Admin Dashboard (React + Vite):**
```powershell
.\run_web.ps1
```
(Or `cd web_admin` then `npm run dev`.)

**Mobile Scanner App (Flutter):**
```powershell
flutter run -t lib/main_mobile.dart --dart-define-from-file=.env.json
```
