import React, { useEffect, useState } from 'react';
import {
  Award,
  BadgeCheck,
  BarChart3,
  BookOpen,
  Building2,
  ClipboardList,
  LayoutDashboard,
  LogOut,
  Users,
} from 'lucide-react';
import PatronModal from './components/PatronModal';
import AttendanceAndVisitorsPage from './pages/AttendanceAndVisitorsPage';
import DashboardPage from './pages/DashboardPage';
import DepartmentsPage from './pages/DepartmentsPage';
import LibraryIdsPage from './pages/LibraryIdsPage';
import PatronsPage from './pages/PatronsPage';
import RankingsPage from './pages/RankingsPage';
import StatisticalReportPage from './pages/StatisticalReportPage';
import { supabase } from './supabaseClient';

export default function App() {
  const [session, setSession] = useState(null);
  const [checkingAuth, setCheckingAuth] = useState(true);
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [authLoading, setAuthLoading] = useState(false);
  const [authError, setAuthError] = useState('');

  const [page, setPage] = useState('dashboard');
  const [attendanceSubTab, setAttendanceSubTab] = useState('attendance');
  const [pendingScansCount, setPendingScansCount] = useState(0);

  const [departments, setDepartments] = useState([]);
  const [users, setUsers] = useState([]);
  const [loadingData, setLoadingData] = useState(false);

  const [patronModalOpen, setPatronModalOpen] = useState(false);
  const [editingPatron, setEditingPatron] = useState(null);
  const [toast, setToast] = useState('');

  function notify(msg) {
    setToast(msg);
    setTimeout(() => {
      setToast((curr) => (curr === msg ? '' : curr));
    }, 3500);
  }

  async function verifyAdmin(user) {
    if (!user) return false;
    const { data, error } = await supabase
      .from('user_profiles')
      .select('role, account_status')
      .eq('id', user.id)
      .maybeSingle();
    if (error || !data || data.role !== 'admin' || data.account_status !== 'active') {
      await supabase.auth.signOut();
      setAuthError(
        'Access denied. Only active Library Administrators or Registrar staff may sign in.',
      );
      return false;
    }
    return true;
  }

  async function loadCoreData() {
    setLoadingData(true);
    try {
      const [deptRes, userRes] = await Promise.all([
        supabase
          .from('departments')
          .select('id, department_name')
          .order('department_name'),
        supabase
          .from('user_profiles')
          .select(
            'id, email, username, first_name, middle_name, last_name, role, account_status, contact_number, profile_photo_url, department_id, departments(department_name), student_profiles(student_number, program, year_level, nickname, gender, date_of_birth, home_address, emergency_contact_name, emergency_contact_number), faculty_profiles(employee_number, position)',
          )
          .in('role', ['student', 'faculty'])
          .order('last_name'),
      ]);
      setDepartments(deptRes.data || []);
      setUsers(userRes.data || []);
    } finally {
      setLoadingData(false);
    }
  }

  useEffect(() => {
    supabase.auth.getSession().then(async ({ data }) => {
      const s = data.session;
      if (s && (await verifyAdmin(s.user))) {
        setSession(s);
        loadCoreData();
      }
      setCheckingAuth(false);
    });

    const { data: listener } = supabase.auth.onAuthStateChange(
      async (_event, newSession) => {
        if (!newSession) {
          setSession(null);
          return;
        }
        if (await verifyAdmin(newSession.user)) {
          setSession(newSession);
          loadCoreData();
        } else {
          setSession(null);
        }
      },
    );

    return () => listener.subscription.unsubscribe();
  }, []);

  async function handleLogin(e) {
    e.preventDefault();
    setAuthError('');
    setAuthLoading(true);
    try {
      const { data, error } = await supabase.auth.signInWithPassword({
        email: email.trim(),
        password,
      });
      if (error) throw error;
      if (!(await verifyAdmin(data.user))) {
        setSession(null);
      }
    } catch (err) {
      setAuthError(err.message || 'Sign in failed.');
    } finally {
      setAuthLoading(false);
    }
  }

  async function handleSignOut() {
    await supabase.auth.signOut();
    setSession(null);
  }

  function navigateTo(nextPage, subTab) {
    setPage(nextPage);
    if (subTab) setAttendanceSubTab(subTab);
  }

  if (checkingAuth) {
    return (
      <div className="login-shell">
        <div className="login-card" style={{ textAlign: 'center' }}>
          Loading NEMSU Library System...
        </div>
      </div>
    );
  }

  if (!session) {
    return (
      <div className="login-shell">
        <div className="login-card">
          <div style={{ textAlign: 'center', marginBottom: 20 }}>
            <BookOpen size={46} color="var(--primary)" />
            <h1 style={{ margin: '10px 0 4px', fontSize: 22, color: 'var(--primary)' }}>
              NEMSU Library Attendance
            </h1>
            <p style={{ margin: 0, fontSize: 13, color: 'var(--muted)' }}>
              Admin &amp; Registrar Staff Web Dashboard
            </p>
          </div>

          <form onSubmit={handleLogin}>
            <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
              <label className="field">
                EMAIL ADDRESS
                <input
                  type="email"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  required
                />
              </label>
              <label className="field">
                PASSWORD
                <input
                  type="password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  required
                />
              </label>
              {authError && (
                <div style={{ color: 'var(--danger)', fontSize: 13 }}>
                  {authError}
                </div>
              )}
              <button type="submit" className="btn" disabled={authLoading}>
                {authLoading ? 'Signing in...' : 'SIGN IN'}
              </button>
            </div>
          </form>

          <p
            style={{
              textAlign: 'center',
              fontSize: 11,
              color: 'var(--muted)',
              marginTop: 18,
              marginBottom: 0,
            }}
          >
            NEMSU – Lianga Campus
          </p>
        </div>
      </div>
    );
  }

  const navItems = [
    {
      id: 'dashboard',
      label: 'Live Dashboard',
      icon: <LayoutDashboard size={17} />,
      badge: pendingScansCount,
    },
    { id: 'patrons', label: 'Patrons', icon: <Users size={17} /> },
    { id: 'ids', label: 'Barcode / QR IDs', icon: <BadgeCheck size={17} /> },
    {
      id: 'attendance',
      label: 'Attendance & Visitors',
      icon: <ClipboardList size={17} />,
    },
    {
      id: 'reports',
      label: 'Statistical Report & Charts',
      icon: <BarChart3 size={17} />,
    },
    { id: 'rankings', label: 'Top Visitor Rankings', icon: <Award size={17} /> },
    { id: 'departments', label: 'Departments', icon: <Building2 size={17} /> },
  ];

  const pageTitle = navItems.find((n) => n.id === page)?.label || 'Dashboard';

  return (
    <div className="app-shell">
      <aside className="sidebar">
        <div className="sidebar-brand">
          <h2>NEMSU Library</h2>
          <p>Lianga Campus • Admin</p>
        </div>
        <div style={{ flex: 1 }}>
          {navItems.map((item) => (
            <button
              key={item.id}
              type="button"
              className={`nav-btn ${page === item.id ? 'active' : ''}`}
              onClick={() => setPage(item.id)}
            >
              {item.icon}
              <span>{item.label}</span>
              {item.badge > 0 && <span className="nav-badge">{item.badge}</span>}
            </button>
          ))}
        </div>
        <button
          type="button"
          className="nav-btn"
          onClick={handleSignOut}
          style={{ marginTop: 12, borderTop: '1px solid rgba(255,255,255,0.16)' }}
        >
          <LogOut size={17} /> Sign Out
        </button>
      </aside>

      <div className="main-area">
        <header className="topbar">
          <h1>{pageTitle}</h1>
          <div className="row">
            <span style={{ fontSize: 12, color: 'var(--muted)' }}>
              {session.user.email}
            </span>
          </div>
        </header>

        <main className="content">
          {page === 'dashboard' && (
            <DashboardPage
              notify={notify}
              onPendingCountChange={setPendingScansCount}
              onNavigate={navigateTo}
              onOpenAddPatron={() => {
                setEditingPatron(null);
                setPatronModalOpen(true);
              }}
            />
          )}

          {page === 'patrons' && (
            <PatronsPage
              users={users}
              loading={loadingData}
              notify={notify}
              onReload={loadCoreData}
              onAdd={() => {
                setEditingPatron(null);
                setPatronModalOpen(true);
              }}
              onEdit={(u) => {
                setEditingPatron(u);
                setPatronModalOpen(true);
              }}
            />
          )}

          {page === 'ids' && <LibraryIdsPage users={users} notify={notify} />}

          {page === 'attendance' && (
            <AttendanceAndVisitorsPage
              initialTab={attendanceSubTab}
              notify={notify}
            />
          )}

          {page === 'reports' && <StatisticalReportPage notify={notify} />}

          {page === 'rankings' && <RankingsPage notify={notify} />}

          {page === 'departments' && (
            <DepartmentsPage
              departments={departments}
              onReload={loadCoreData}
              notify={notify}
            />
          )}
        </main>
      </div>

      <PatronModal
        open={patronModalOpen}
        departments={departments}
        existingUser={editingPatron}
        onClose={() => setPatronModalOpen(false)}
        onSaved={loadCoreData}
        notify={notify}
      />

      {toast && <div className="toast">{toast}</div>}
    </div>
  );
}
