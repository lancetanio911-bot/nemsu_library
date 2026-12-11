import React, { useEffect, useMemo, useState } from 'react';
import { Download, LogOut, Plus, Printer, Search, Trash2 } from 'lucide-react';
import {
  csvEscape,
  firstEmbedded,
  formatDateTime,
  formatIsoDate,
  formatTimeOnly,
  fullName,
  supabase,
} from '../supabaseClient';

export default function AttendanceAndVisitorsPage({ initialTab = 'attendance', notify }) {
  const [tab, setTab] = useState(initialTab);
  const [records, setRecords] = useState([]);
  const [usersById, setUsersById] = useState({});
  const [visitors, setVisitors] = useState([]);
  const [loading, setLoading] = useState(true);

  const [search, setSearch] = useState('');
  const [statusFilter, setStatusFilter] = useState('all');

  // Visitor logbook (FM-LIBS-011) form state
  const [visitorName, setVisitorName] = useState('');
  const [visitorDept, setVisitorDept] = useState('');
  const [visitorPurpose, setVisitorPurpose] = useState('');
  const [savingVisitor, setSavingVisitor] = useState(false);

  useEffect(() => {
    setTab(initialTab);
  }, [initialTab]);

  async function loadAll() {
    setLoading(true);
    try {
      const [attRes, visRes] = await Promise.all([
        supabase
          .from('attendance')
          .select('id, user_id, visit_date, time_in, time_out, attendance_status, purpose, remarks')
          .order('time_in', { ascending: false })
          .limit(500),
        supabase
          .from('visitor_logs')
          .select('*')
          .order('visit_date', { ascending: false })
          .order('time_in', { ascending: false })
          .limit(300),
      ]);

      const attRows = attRes.data || [];
      const uids = [...new Set(attRows.map((r) => r.user_id).filter(Boolean))];
      const userMap = {};
      if (uids.length) {
        const { data: profiles } = await supabase
          .from('user_profiles')
          .select(
            'id, first_name, middle_name, last_name, role, departments(department_name), student_profiles(student_number, program), faculty_profiles(employee_number)',
          )
          .in('id', uids);
        for (const p of profiles || []) userMap[p.id] = p;
      }

      setRecords(attRows);
      setUsersById(userMap);
      setVisitors(visRes.data || []);
    } catch (err) {
      notify(`Unable to load logs: ${err.message || err}`);
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadAll();
  }, []);

  const filteredAttendance = useMemo(() => {
    const q = search.trim().toLowerCase();
    return records.filter((r) => {
      if (statusFilter !== 'all' && r.attendance_status !== statusFilter) return false;
      if (!q) return true;
      const u = usersById[r.user_id];
      const sp = firstEmbedded(u?.student_profiles);
      const fp = firstEmbedded(u?.faculty_profiles);
      const dept = firstEmbedded(u?.departments);
      return [
        fullName(u),
        sp?.student_number,
        fp?.employee_number,
        dept?.department_name,
        r.purpose,
        r.remarks,
      ]
        .filter(Boolean)
        .join(' ')
        .toLowerCase()
        .includes(q);
    });
  }, [records, usersById, search, statusFilter]);

  async function manualTimeOut(rec) {
    try {
      const { error } = await supabase
        .from('attendance')
        .update({
          time_out: new Date().toISOString(),
          attendance_status: 'completed',
          remarks: rec.remarks || 'Manual time-out by staff',
        })
        .eq('id', rec.id);
      if (error) throw error;
      notify('Time-out recorded.');
      loadAll();
    } catch (err) {
      notify(`Error: ${err.message || err}`);
    }
  }

  async function voidRecord(rec) {
    const reason = window.prompt('Reason for voiding this attendance record:', 'Duplicate / invalid scan');
    if (reason === null) return;
    try {
      const { error } = await supabase.rpc('void_attendance', {
        p_attendance_id: rec.id,
        p_notes: reason || null,
      });
      if (error) throw error;
      notify('Attendance record voided.');
      loadAll();
    } catch (err) {
      notify(`Error: ${err.message || err}`);
    }
  }

  function exportAttendanceCsv() {
    const lines = [
      'ID Number,Name,Role,Department,Visit Date,Time-In,Time-Out,Purpose,Status,Remarks',
      ...filteredAttendance.map((r) => {
        const u = usersById[r.user_id];
        const sp = firstEmbedded(u?.student_profiles);
        const fp = firstEmbedded(u?.faculty_profiles);
        const dept = firstEmbedded(u?.departments);
        const idNum = u?.role === 'student' ? sp?.student_number : fp?.employee_number;
        return [
          idNum || '',
          fullName(u),
          u?.role || '',
          dept?.department_name || '',
          formatIsoDate(r.visit_date),
          formatDateTime(r.time_in),
          formatDateTime(r.time_out),
          r.purpose || '',
          r.attendance_status,
          r.remarks || '',
        ]
          .map(csvEscape)
          .join(',');
      }),
    ];
    const blob = new Blob([lines.join('\n')], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `nemsu_library_attendance_${new Date().toISOString().slice(0, 10)}.csv`;
    a.click();
    URL.revokeObjectURL(url);
  }

  async function addVisitor(e) {
    e.preventDefault();
    if (!visitorName.trim()) {
      notify("Visitor's name is required.");
      return;
    }
    setSavingVisitor(true);
    try {
      const { data: authData } = await supabase.auth.getUser();
      const { error } = await supabase.from('visitor_logs').insert({
        visitor_name: visitorName.trim(),
        department_or_affiliation: visitorDept.trim(),
        purpose: visitorPurpose.trim(),
        recorded_by: authData?.user?.id || null,
      });
      if (error) throw error;
      setVisitorName('');
      setVisitorDept('');
      setVisitorPurpose('');
      notify('Visitor timed in on Public User Logbook.');
      loadAll();
    } catch (err) {
      notify(`Unable to log visitor: ${err.message || err}`);
    } finally {
      setSavingVisitor(false);
    }
  }

  async function visitorTimeOut(v) {
    try {
      const { error } = await supabase
        .from('visitor_logs')
        .update({
          time_out: new Date().toISOString(),
          status: 'completed',
        })
        .eq('id', v.id);
      if (error) throw error;
      notify('Visitor time-out recorded.');
      loadAll();
    } catch (err) {
      notify(`Error: ${err.message || err}`);
    }
  }

  return (
    <div>
      <div className="row no-print" style={{ marginBottom: 14 }}>
        <button
          type="button"
          className={`btn ${tab === 'attendance' ? '' : 'btn-outline'}`}
          onClick={() => setTab('attendance')}
        >
          Student &amp; Faculty Attendance Logs
        </button>
        <button
          type="button"
          className={`btn ${tab === 'visitors' ? '' : 'btn-outline'}`}
          onClick={() => setTab('visitors')}
        >
          Public User&apos;s / Visitor Logbook (FM-LIBS-011)
        </button>
      </div>

      {tab === 'attendance' ? (
        <div className="card">
          <div className="row no-print" style={{ justifyContent: 'space-between', marginBottom: 12 }}>
            <div className="row" style={{ flex: 1 }}>
              <div style={{ position: 'relative', flex: 1, minWidth: 220 }}>
                <Search
                  size={16}
                  style={{ position: 'absolute', left: 10, top: 11, color: '#94a3b8' }}
                />
                <input
                  value={search}
                  onChange={(e) => setSearch(e.target.value)}
                  placeholder="Search ID, name, department..."
                  style={{ width: '100%', paddingLeft: 32 }}
                />
              </div>
              <select value={statusFilter} onChange={(e) => setStatusFilter(e.target.value)}>
                <option value="all">All Statuses</option>
                <option value="inside">Inside</option>
                <option value="completed">Completed</option>
                <option value="voided">Voided</option>
              </select>
            </div>
            <div className="row">
              <button type="button" className="btn btn-outline btn-sm" onClick={exportAttendanceCsv}>
                <Download size={14} /> Export CSV
              </button>
              <button type="button" className="btn btn-sm" onClick={() => window.print()}>
                <Printer size={14} /> Print
              </button>
            </div>
          </div>

          {loading ? (
            <p>Loading attendance...</p>
          ) : (
            <div className="table-wrap">
              <table>
                <thead>
                  <tr>
                    <th>ID Number</th>
                    <th>Name</th>
                    <th>Department</th>
                    <th>Date</th>
                    <th>Time-In</th>
                    <th>Time-Out</th>
                    <th>Purpose</th>
                    <th>Status</th>
                    <th className="no-print">Actions</th>
                  </tr>
                </thead>
                <tbody>
                  {filteredAttendance.map((r) => {
                    const u = usersById[r.user_id];
                    const sp = firstEmbedded(u?.student_profiles);
                    const fp = firstEmbedded(u?.faculty_profiles);
                    const dept = firstEmbedded(u?.departments);
                    const idNum =
                      u?.role === 'student' ? sp?.student_number : fp?.employee_number;
                    const cls =
                      r.attendance_status === 'completed'
                        ? 'pill-green'
                        : r.attendance_status === 'inside'
                          ? 'pill-blue'
                          : 'pill-gray';

                    return (
                      <tr key={r.id}>
                        <td>{idNum || '—'}</td>
                        <td>{fullName(u)}</td>
                        <td>{dept?.department_name || sp?.program || '—'}</td>
                        <td>{formatIsoDate(r.visit_date)}</td>
                        <td>{formatTimeOnly(r.time_in)}</td>
                        <td>{formatTimeOnly(r.time_out)}</td>
                        <td>{r.purpose || '—'}</td>
                        <td>
                          <span className={`pill ${cls}`}>{r.attendance_status}</span>
                        </td>
                        <td className="no-print">
                          <div className="row">
                            {r.attendance_status === 'inside' && (
                              <button
                                type="button"
                                className="btn btn-outline btn-sm"
                                onClick={() => manualTimeOut(r)}
                              >
                                <LogOut size={13} /> Time-Out
                              </button>
                            )}
                            {r.attendance_status !== 'voided' && (
                              <button
                                type="button"
                                className="btn btn-outline btn-sm"
                                style={{ color: 'var(--danger)' }}
                                onClick={() => voidRecord(r)}
                              >
                                <Trash2 size={13} /> Void
                              </button>
                            )}
                          </div>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}
        </div>
      ) : (
        <div>
          <div className="card no-print">
            <h2 className="card-title">Log Walk-in Visitor / Public User (FM-LIBS-011)</h2>
            <form onSubmit={addVisitor} className="grid-3">
              <label className="field">
                NAME OF VISITOR / FACULTY *
                <input
                  value={visitorName}
                  onChange={(e) => setVisitorName(e.target.value)}
                  placeholder="Full Name"
                  required
                />
              </label>
              <label className="field">
                DEPARTMENT / AFFILIATION
                <input
                  value={visitorDept}
                  onChange={(e) => setVisitorDept(e.target.value)}
                  placeholder="e.g. MAED / Alumni / Guest"
                />
              </label>
              <label className="field">
                PURPOSE
                <input
                  value={visitorPurpose}
                  onChange={(e) => setVisitorPurpose(e.target.value)}
                  placeholder="e.g. TOR / Hon. Dismissal / Research"
                />
              </label>
              <div>
                <button type="submit" className="btn" disabled={savingVisitor}>
                  <Plus size={15} /> {savingVisitor ? 'Logging...' : 'Time-In Visitor'}
                </button>
              </div>
            </form>
          </div>

          <div className="card">
            <div className="row" style={{ justifyContent: 'space-between', marginBottom: 10 }}>
              <div>
                <div style={{ fontWeight: 700, fontSize: 15, color: 'var(--primary)' }}>
                  LIBRARY USER&apos;S LOGBOOK FORM — PUBLIC USER&apos;S LOGBOOK
                </div>
                <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                  FM-LIBS-011 / REV001 / NEMSU - Lianga Campus
                </div>
              </div>
              <button type="button" className="btn btn-outline btn-sm no-print" onClick={() => window.print()}>
                <Printer size={14} /> Print Logbook
              </button>
            </div>

            <div className="table-wrap">
              <table className="excel-table">
                <thead>
                  <tr>
                    <th>No</th>
                    <th>Date</th>
                    <th>Time-In</th>
                    <th>Time-Out</th>
                    <th>Name</th>
                    <th>Department</th>
                    <th>Purpose</th>
                    <th className="no-print">Action</th>
                  </tr>
                </thead>
                <tbody>
                  {visitors.length === 0 ? (
                    <tr>
                      <td colSpan={8} style={{ textAlign: 'center', color: 'var(--muted)' }}>
                        No visitor log entries yet.
                      </td>
                    </tr>
                  ) : (
                    visitors.map((v, idx) => (
                      <tr key={v.id}>
                        <td>{idx + 1}</td>
                        <td>{formatIsoDate(v.visit_date)}</td>
                        <td>{formatTimeOnly(v.time_in)}</td>
                        <td>{v.time_out ? formatTimeOnly(v.time_out) : 'Inside'}</td>
                        <td style={{ textAlign: 'left' }}>{v.visitor_name}</td>
                        <td>{v.department_or_affiliation || '—'}</td>
                        <td>{v.purpose || '—'}</td>
                        <td className="no-print">
                          {v.status === 'inside' ? (
                            <button
                              type="button"
                              className="btn btn-sm btn-outline"
                              onClick={() => visitorTimeOut(v)}
                            >
                              Time-Out
                            </button>
                          ) : (
                            <span className="pill pill-green">Done</span>
                          )}
                        </td>
                      </tr>
                    ))
                  )}
                </tbody>
              </table>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
