import React, { useEffect, useState } from 'react';
import {
  Check,
  LogIn,
  QrCode,
  RefreshCw,
  UserPlus,
  Users,
  X,
} from 'lucide-react';
import {
  firstEmbedded,
  formatDateTime,
  fullName,
  supabase,
} from '../supabaseClient';

const PURPOSE_PRESETS = [
  'Study / Reading',
  'Borrow / Return Book',
  'Research / Thesis',
  'Computer / Internet',
  'Clearance / Signing',
];

export default function DashboardPage({
  onOpenAddPatron,
  onNavigate,
  onPendingCountChange,
  notify,
}) {
  const [pendingScans, setPendingScans] = useState([]);
  const [stats, setStats] = useState({
    inside: 0,
    todayVisits: 0,
    visitorsInside: 0,
    activePatrons: 0,
  });
  const [autoConfirm, setAutoConfirm] = useState(false);
  const [resolvingId, setResolvingId] = useState(null);
  const [purposeByScan, setPurposeByScan] = useState({});
  const [manualCode, setManualCode] = useState('');
  const [manualAction, setManualAction] = useState('time_in');
  const [submittingManual, setSubmittingManual] = useState(false);

  async function loadStats() {
    const today = new Date().toISOString().slice(0, 10);
    const [insideRes, todayRes, patronsRes, visitorsRes] = await Promise.all([
      supabase
        .from('attendance')
        .select('id', { count: 'exact', head: true })
        .eq('attendance_status', 'inside'),
      supabase
        .from('attendance')
        .select('id', { count: 'exact', head: true })
        .eq('visit_date', today)
        .neq('attendance_status', 'voided'),
      supabase
        .from('user_profiles')
        .select('id', { count: 'exact', head: true })
        .in('role', ['student', 'faculty'])
        .eq('account_status', 'active'),
      supabase
        .from('visitor_logs')
        .select('id', { count: 'exact', head: true })
        .eq('status', 'inside'),
    ]);

    setStats({
      inside: insideRes.count || 0,
      todayVisits: todayRes.count || 0,
      activePatrons: patronsRes.count || 0,
      visitorsInside: visitorsRes.count || 0,
    });
  }

  async function loadPendingScans(autoConfirmFlag = autoConfirm) {
    const { data: queueRows, error } = await supabase
      .from('attendance_scan_queue')
      .select('id, user_id, scanned_code, requested_action, status, scanned_at')
      .eq('status', 'pending')
      .order('scanned_at', { ascending: false })
      .limit(30);

    if (error) return;
    const rows = queueRows || [];
    const uids = [...new Set(rows.map((r) => r.user_id).filter(Boolean))];
    const usersById = {};
    if (uids.length) {
      const { data: profiles } = await supabase
        .from('user_profiles')
        .select(
          'id, first_name, middle_name, last_name, role, departments(department_name), student_profiles(student_number, program, year_level), faculty_profiles(employee_number, position)',
        )
        .in('id', uids);
      for (const p of profiles || []) {
        usersById[p.id] = p;
      }
    }

    const enriched = rows.map((r) => ({ ...r, patron: usersById[r.user_id] || null }));
    setPendingScans(enriched);
    onPendingCountChange?.(enriched.length);

    if (autoConfirmFlag && enriched.length > 0) {
      for (const row of enriched) {
        await resolveScan(row.id, 'confirm', true, 'Library Visit');
      }
    }
  }

  async function resolveScan(
    queueId,
    decision,
    silent = false,
    overridePurpose = null,
  ) {
    setResolvingId(queueId);
    try {
      const purposeText =
        overridePurpose !== null
          ? overridePurpose
          : (purposeByScan[queueId] || '').trim();
      const { data, error } = await supabase.rpc('resolve_attendance_scan', {
        p_queue_id: queueId,
        p_decision: decision,
        p_notes: null,
        p_purpose: purposeText || null,
      });
      if (error) throw error;
      if (!silent) {
        const actionLabel =
          data?.action === 'time_out' ? 'Time-Out' : 'Time-In';
        notify(
          decision === 'confirm'
            ? `Confirmed ${actionLabel}${purposeText ? ` (${purposeText})` : ''}.`
            : 'Scan rejected.',
        );
      }
      setPurposeByScan((prev) => {
        const next = { ...prev };
        delete next[queueId];
        return next;
      });
      await Promise.all([loadPendingScans(false), loadStats()]);
    } catch (err) {
      if (!silent) notify(`Unable to process scan: ${err.message || err}`);
    } finally {
      setResolvingId(null);
    }
  }

  async function handleManualScan(e) {
    e.preventDefault();
    if (!manualCode.trim()) return;
    setSubmittingManual(true);
    try {
      const { data, error } = await supabase.rpc('submit_attendance_scan', {
        p_scanned_code: manualCode.trim(),
        p_requested_action: manualAction,
      });
      if (error) throw error;
      if (!data?.success) {
        notify(data?.message || 'ID not recognized.');
      } else {
        notify(
          `${data.first_name || ''} ${data.last_name || ''} queued (${data.action === 'time_out' ? 'TIME-OUT' : 'TIME-IN'}).`,
        );
        setManualCode('');
        await loadPendingScans(autoConfirm);
      }
    } catch (err) {
      notify(`Scan failed: ${err.message || err}`);
    } finally {
      setSubmittingManual(false);
    }
  }

  useEffect(() => {
    loadStats();
    loadPendingScans();

    const channel = supabase
      .channel('admin-live-scan-queue')
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'attendance_scan_queue' },
        () => loadPendingScans(),
      )
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'attendance' },
        () => loadStats(),
      )
      .subscribe();

    return () => {
      supabase.removeChannel(channel);
    };
  }, []);

  return (
    <div>
      <div className="stats-grid">
        <div className="stat-box">
          <LogIn size={20} color="#2563eb" />
          <div className="num">{stats.inside}</div>
          <div className="lbl">Currently Inside (Students/Faculty)</div>
        </div>
        <div className="stat-box">
          <QrCode size={20} color="#15803d" />
          <div className="num">{stats.todayVisits}</div>
          <div className="lbl">Today&apos;s Total Visits</div>
        </div>
        <div className="stat-box">
          <Users size={20} color="#d97706" />
          <div className="num">{stats.visitorsInside}</div>
          <div className="lbl">Walk-in Visitors Inside</div>
        </div>
        <div className="stat-box">
          <Users size={20} color="var(--primary)" />
          <div className="num">{stats.activePatrons}</div>
          <div className="lbl">Registered Active Patrons</div>
        </div>
      </div>

      <div className="card">
        <div className="row" style={{ justifyContent: 'space-between', marginBottom: 10 }}>
          <h2 className="card-title" style={{ margin: 0 }}>
            <QrCode size={19} /> Live Mobile Scan Confirmations
            {pendingScans.length > 0 && (
              <span className="pill pill-orange">{pendingScans.length} Pending</span>
            )}
          </h2>
          <div className="row">
            <label className="row" style={{ fontSize: 13, cursor: 'pointer' }}>
              <input
                type="checkbox"
                checked={autoConfirm}
                onChange={(e) => {
                  const v = e.target.checked;
                  setAutoConfirm(v);
                  if (v) loadPendingScans(true);
                }}
              />
              Auto-confirm scans
            </label>
            <button
              type="button"
              className="btn btn-outline btn-sm"
              onClick={() => {
                loadPendingScans();
                loadStats();
              }}
            >
              <RefreshCw size={14} /> Refresh
            </button>
          </div>
        </div>

        <form onSubmit={handleManualScan} className="row" style={{ marginBottom: 14 }}>
          <select
            value={manualAction}
            onChange={(e) => setManualAction(e.target.value)}
            style={{ width: 130, fontWeight: 600 }}
          >
            <option value="time_in">TIME-IN</option>
            <option value="time_out">TIME-OUT</option>
          </select>
          <input
            value={manualCode}
            onChange={(e) => setManualCode(e.target.value)}
            placeholder="Quick manual Student ID or Employee ID (e.g. 1003295)..."
            style={{ flex: 1, minWidth: 220 }}
          />
          <button type="submit" className="btn btn-outline" disabled={submittingManual}>
            {submittingManual ? 'Sending...' : 'Queue Scan'}
          </button>
        </form>

        {pendingScans.length === 0 ? (
          <p style={{ color: 'var(--muted)', margin: '8px 0 0', fontSize: 13 }}>
            Waiting for scans from the Flutter Mobile Scanner app. Scanned Student ID barcodes and Faculty QR codes appear here automatically for confirmation.
          </p>
        ) : (
          pendingScans.map((scan) => {
            const p = scan.patron;
            const role = p?.role || 'patron';
            const sp = firstEmbedded(p?.student_profiles);
            const fp = firstEmbedded(p?.faculty_profiles);
            const dept = firstEmbedded(p?.departments);
            const idNum =
              role === 'student'
                ? sp?.student_number || scan.scanned_code
                : fp?.employee_number || scan.scanned_code;
            const isOut = scan.requested_action === 'time_out';
            const busy = resolvingId === scan.id;
            const purposeVal = purposeByScan[scan.id] || '';

            return (
              <div
                key={scan.id}
                className="scan-queue-item"
                style={{ flexDirection: 'column', alignItems: 'stretch' }}
              >
                <div className="row" style={{ justifyContent: 'space-between' }}>
                  <div>
                    <div className="row" style={{ marginBottom: 4 }}>
                      <strong style={{ fontSize: 15 }}>
                        {p ? fullName(p) : `Scanned ID: ${scan.scanned_code}`}
                      </strong>
                      <span className={`pill ${isOut ? 'pill-orange' : 'pill-green'}`}>
                        {isOut ? 'TIME-OUT' : 'TIME-IN'}
                      </span>
                    </div>
                    <div style={{ fontSize: 13 }}>
                      {role.toUpperCase()} • ID: <strong>{idNum}</strong>
                      {sp?.program ? ` • ${sp.program}` : ''}
                      {dept?.department_name ? ` • ${dept.department_name}` : ''}
                    </div>
                    <div style={{ fontSize: 11, color: 'var(--muted)', marginTop: 2 }}>
                      Scanned at {formatDateTime(scan.scanned_at)}
                    </div>
                  </div>
                  <div className="row">
                    <button
                      type="button"
                      className="btn btn-outline btn-sm"
                      style={{ color: 'var(--danger)', borderColor: '#fecaca' }}
                      disabled={busy}
                      onClick={() => resolveScan(scan.id, 'reject')}
                    >
                      <X size={15} /> Reject
                    </button>
                    <button
                      type="button"
                      className={`btn btn-sm ${isOut ? 'btn-warning' : 'btn-success'}`}
                      disabled={busy}
                      onClick={() => resolveScan(scan.id, 'confirm')}
                    >
                      <Check size={15} /> {isOut ? 'Confirm Time-Out' : 'Confirm Time-In'}
                    </button>
                  </div>
                </div>

                {!isOut && (
                  <div
                    style={{
                      borderTop: '1px solid rgba(23, 74, 115, 0.15)',
                      paddingTop: 10,
                      marginTop: 4,
                    }}
                  >
                    <div className="row" style={{ marginBottom: 6 }}>
                      <input
                        value={purposeVal}
                        onChange={(e) =>
                          setPurposeByScan((prev) => ({
                            ...prev,
                            [scan.id]: e.target.value,
                          }))
                        }
                        placeholder="Purpose of visit (e.g. Study, Borrow Book, Research)..."
                        style={{ flex: 1, minWidth: 220, background: '#fff' }}
                      />
                    </div>
                    <div className="row" style={{ gap: 6 }}>
                      {PURPOSE_PRESETS.map((preset) => (
                        <button
                          key={preset}
                          type="button"
                          className="btn btn-outline btn-sm"
                          style={{
                            fontSize: 11,
                            padding: '4px 9px',
                            background:
                              purposeVal === preset ? 'var(--primary)' : '#fff',
                            color: purposeVal === preset ? '#fff' : 'var(--primary)',
                          }}
                          onClick={() =>
                            setPurposeByScan((prev) => ({
                              ...prev,
                              [scan.id]: preset,
                            }))
                          }
                        >
                          {preset}
                        </button>
                      ))}
                    </div>
                  </div>
                )}
              </div>
            );
          })
        )}
      </div>

      <div className="grid-2">
        <div className="card">
          <h3 className="card-title">
            <UserPlus size={18} /> Registrar Quick Actions
          </h3>
          <p style={{ fontSize: 13, color: 'var(--muted)', marginTop: 0 }}>
            Add a student or faculty member from the Library Patron Information Form or log a walk-in visitor.
          </p>
          <div className="row">
            <button type="button" className="btn" onClick={onOpenAddPatron}>
              <UserPlus size={15} /> Add Student / Faculty
            </button>
            <button
              type="button"
              className="btn btn-outline"
              onClick={() => onNavigate('attendance', 'visitors')}
            >
              Open Visitor Logbook
            </button>
          </div>
        </div>

        <div className="card">
          <h3 className="card-title">Reports &amp; IDs</h3>
          <p style={{ fontSize: 13, color: 'var(--muted)', marginTop: 0 }}>
            Generate Student ID barcodes, view monthly attendance charts, or print departmental statistical reports.
          </p>
          <div className="row">
            <button
              type="button"
              className="btn btn-outline"
              onClick={() => onNavigate('ids')}
            >
              Generate / Print IDs
            </button>
            <button
              type="button"
              className="btn btn-outline"
              onClick={() => onNavigate('reports')}
            >
              Statistical Report &amp; Charts
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
