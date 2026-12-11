import React, { useMemo, useState } from 'react';
import { Edit2, Plus, Search, ShieldAlert, ShieldCheck } from 'lucide-react';
import { firstEmbedded, fullName, supabase } from '../supabaseClient';

export default function PatronsPage({
  users,
  loading,
  onAdd,
  onEdit,
  onReload,
  notify,
}) {
  const [search, setSearch] = useState('');
  const [roleFilter, setRoleFilter] = useState('all');
  const [statusFilter, setStatusFilter] = useState('all');
  const [busyId, setBusyId] = useState(null);

  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase();
    return users.filter((u) => {
      if (roleFilter !== 'all' && u.role !== roleFilter) return false;
      if (statusFilter !== 'all' && u.account_status !== statusFilter) return false;
      if (!q) return true;
      const sp = firstEmbedded(u.student_profiles);
      const fp = firstEmbedded(u.faculty_profiles);
      const dept = firstEmbedded(u.departments);
      const hay = [
        fullName(u),
        u.email,
        u.username,
        sp?.student_number,
        sp?.program,
        fp?.employee_number,
        fp?.position,
        dept?.department_name,
      ]
        .filter(Boolean)
        .join(' ')
        .toLowerCase();
      return hay.includes(q);
    });
  }, [users, search, roleFilter, statusFilter]);

  async function toggleStatus(user) {
    const isSuspending = user.account_status === 'active';
    const nextStatus = isSuspending ? 'suspended' : 'active';
    setBusyId(user.id);
    try {
      const { error } = await supabase
        .from('user_profiles')
        .update({
          account_status: nextStatus,
          updated_at: new Date().toISOString(),
        })
        .eq('id', user.id);
      if (error) throw error;
      notify(isSuspending ? 'Patron suspended.' : 'Patron reactivated.');
      onReload();
    } catch (err) {
      notify(`Failed: ${err.message || err}`);
    } finally {
      setBusyId(null);
    }
  }

  return (
    <div>
      <div className="card">
        <div className="row" style={{ justifyContent: 'space-between', marginBottom: 12 }}>
          <h2 className="card-title" style={{ margin: 0 }}>
            Patron Management (Students &amp; Faculty)
          </h2>
          <button type="button" className="btn" onClick={onAdd}>
            <Plus size={16} /> Add Patron
          </button>
        </div>

        <div className="row">
          <div style={{ position: 'relative', flex: 1, minWidth: 240 }}>
            <Search
              size={16}
              style={{ position: 'absolute', left: 10, top: 11, color: '#94a3b8' }}
            />
            <input
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="Search by Student ID, Employee ID, Name, Course, Username..."
              style={{ width: '100%', paddingLeft: 32 }}
            />
          </div>
          <select value={roleFilter} onChange={(e) => setRoleFilter(e.target.value)}>
            <option value="all">All Roles</option>
            <option value="student">Students</option>
            <option value="faculty">Faculty</option>
          </select>
          <select value={statusFilter} onChange={(e) => setStatusFilter(e.target.value)}>
            <option value="all">All Statuses</option>
            <option value="active">Active</option>
            <option value="suspended">Suspended</option>
          </select>
        </div>
      </div>

      <div className="card">
        {loading ? (
          <p>Loading patrons...</p>
        ) : filtered.length === 0 ? (
          <p style={{ color: 'var(--muted)' }}>No patrons match your search.</p>
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>ID Number</th>
                  <th>Name</th>
                  <th>Role</th>
                  <th>Course / Dept</th>
                  <th>Year</th>
                  <th>Cell No.</th>
                  <th>Contact Person</th>
                  <th>Status</th>
                  <th>Actions</th>
                </tr>
              </thead>
              <tbody>
                {filtered.map((u) => {
                  const isStudent = u.role === 'student';
                  const sp = firstEmbedded(u.student_profiles);
                  const fp = firstEmbedded(u.faculty_profiles);
                  const dept = firstEmbedded(u.departments);
                  const idNum = isStudent
                    ? sp?.student_number || '—'
                    : fp?.employee_number || '—';
                  const pillCls =
                    u.account_status === 'active'
                      ? 'pill-green'
                      : u.account_status === 'suspended'
                        ? 'pill-red'
                        : 'pill-orange';

                  return (
                    <tr key={u.id}>
                      <td>
                        <strong>{idNum}</strong>
                      </td>
                      <td>
                        <div>{fullName(u)}</div>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                          {u.username ? `@${u.username}` : u.email || ''}
                        </div>
                      </td>
                      <td>{u.role.toUpperCase()}</td>
                      <td>
                        {isStudent
                          ? sp?.program || dept?.department_name || '—'
                          : fp?.position || dept?.department_name || 'FACULTY'}
                      </td>
                      <td>{isStudent && sp?.year_level ? `Year ${sp.year_level}` : '—'}</td>
                      <td>{u.contact_number || '—'}</td>
                      <td>
                        {sp?.emergency_contact_name
                          ? `${sp.emergency_contact_name} (${sp.emergency_contact_number || '-'})`
                          : '—'}
                      </td>
                      <td>
                        <span className={`pill ${pillCls}`}>{u.account_status}</span>
                      </td>
                      <td>
                        <div className="row">
                          <button
                            type="button"
                            className="btn btn-outline btn-sm"
                            onClick={() => onEdit(u)}
                          >
                            <Edit2 size={13} /> Edit
                          </button>
                          {(u.account_status === 'active' ||
                            u.account_status === 'suspended') && (
                            <button
                              type="button"
                              className="btn btn-outline btn-sm"
                              disabled={busyId === u.id}
                              onClick={() => toggleStatus(u)}
                            >
                              {u.account_status === 'active' ? (
                                <>
                                  <ShieldAlert size={13} /> Suspend
                                </>
                              ) : (
                                <>
                                  <ShieldCheck size={13} /> Activate
                                </>
                              )}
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
    </div>
  );
}
