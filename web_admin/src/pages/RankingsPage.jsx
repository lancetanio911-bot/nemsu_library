import React, { useEffect, useMemo, useState } from 'react';
import { Award, RefreshCw } from 'lucide-react';
import { firstEmbedded, fullName, supabase } from '../supabaseClient';

export default function RankingsPage({ notify }) {
  const now = new Date();
  const [startDate, setStartDate] = useState(
    `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-01`,
  );
  const [endDate, setEndDate] = useState(
    new Date(now.getFullYear(), now.getMonth() + 1, 0)
      .toISOString()
      .slice(0, 10),
  );
  const [departments, setDepartments] = useState([]);
  const [attendance, setAttendance] = useState([]);
  const [loading, setLoading] = useState(true);

  async function loadRankings() {
    setLoading(true);
    try {
      const [deptRes, attRes] = await Promise.all([
        supabase
          .from('departments')
          .select('id, department_name')
          .order('department_name'),
        supabase
          .from('attendance')
          .select(
            'id, user_id, visit_date, attendance_status, user_profiles!inner(id, first_name, middle_name, last_name, role, department_id, student_profiles(student_number), faculty_profiles(employee_number))',
          )
          .gte('visit_date', startDate)
          .lte('visit_date', endDate)
          .neq('attendance_status', 'voided')
          .limit(5000),
      ]);
      setDepartments(deptRes.data || []);
      setAttendance(attRes.data || []);
    } catch (err) {
      notify(`Unable to load rankings: ${err.message || err}`);
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadRankings();
  }, [startDate, endDate]);

  const rankedByDept = useMemo(() => {
    return departments
      .filter((d) => d.department_name.toUpperCase() !== 'VISITOR')
      .map((dept) => {
        const countByRole = (role) => {
          const counts = {};
          const users = {};
          for (const row of attendance) {
            const up = firstEmbedded(row.user_profiles);
            if (!up || up.role !== role || up.department_id !== dept.id) continue;
            counts[up.id] = (counts[up.id] || 0) + 1;
            users[up.id] = up;
          }
          return Object.entries(counts)
            .map(([uid, visits]) => ({ user: users[uid], visits }))
            .sort((a, b) => b.visits - a.visits || fullName(a.user).localeCompare(fullName(b.user)));
        };

        return {
          dept,
          students: countByRole('student'),
          faculty: countByRole('faculty'),
        };
      });
  }, [departments, attendance]);

  return (
    <div>
      <div className="card">
        <div className="row" style={{ justifyContent: 'space-between' }}>
          <h2 className="card-title" style={{ margin: 0 }}>
            <Award size={19} /> Top Visitor Rankings Per Department
          </h2>
          <div className="row">
            <label className="field">
              FROM
              <input
                type="date"
                value={startDate}
                onChange={(e) => setStartDate(e.target.value)}
              />
            </label>
            <label className="field">
              TO
              <input
                type="date"
                value={endDate}
                onChange={(e) => setEndDate(e.target.value)}
              />
            </label>
            <button type="button" className="btn btn-outline" onClick={loadRankings}>
              <RefreshCw size={15} /> Refresh
            </button>
          </div>
        </div>
      </div>

      {loading ? (
        <div className="card">Loading rankings...</div>
      ) : (
        <div className="grid-2">
          {rankedByDept.map(({ dept, students, faculty }) => (
            <div key={dept.id} className="card">
              <h3 className="card-title">{dept.department_name}</h3>
              <RankList title="Top Students" items={students} />
              <div style={{ height: 10 }} />
              <RankList title="Top Faculty" items={faculty} />
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

function RankList({ title, items }) {
  const topVisits = items[0]?.visits || 0;
  const hasTie = items.filter((i) => i.visits === topVisits).length > 1;
  return (
    <div>
      <div className="row" style={{ marginBottom: 4 }}>
        <strong style={{ fontSize: 13 }}>{title}</strong>
        {hasTie && <span className="pill pill-orange">TIE — staff decides</span>}
      </div>
      {items.length === 0 ? (
        <div style={{ fontSize: 12, color: 'var(--muted)' }}>No visits recorded.</div>
      ) : (
        items.slice(0, 5).map((item, idx) => (
          <div
            key={item.user.id}
            className="row"
            style={{ justifyContent: 'space-between', fontSize: 13, padding: '3px 0' }}
          >
            <span>
              <strong>#{idx + 1}</strong> {fullName(item.user)}
            </span>
            <span className="pill pill-blue">{item.visits} visit(s)</span>
          </div>
        ))
      )}
    </div>
  );
}
