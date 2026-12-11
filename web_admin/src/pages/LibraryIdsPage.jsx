import React, { useEffect, useMemo, useState } from 'react';
import { BadgeCheck, Printer, Search } from 'lucide-react';
import { BarcodeSvg, QrCanvas } from '../components/BarcodeQr';
import { firstEmbedded, fullName, supabase } from '../supabaseClient';

export default function LibraryIdsPage({ users, notify }) {
  const [search, setSearch] = useState('');
  const [roleFilter, setRoleFilter] = useState('all');
  const [selectedUser, setSelectedUser] = useState(null);
  const [photoUrl, setPhotoUrl] = useState(null);
  const [idApps, setIdApps] = useState({});
  const [savingStatus, setSavingStatus] = useState(false);

  const activeUsers = useMemo(
    () => users.filter((u) => u.account_status === 'active'),
    [users],
  );

  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase();
    return activeUsers.filter((u) => {
      if (roleFilter !== 'all' && u.role !== roleFilter) return false;
      if (!q) return true;
      const sp = firstEmbedded(u.student_profiles);
      const fp = firstEmbedded(u.faculty_profiles);
      const idNum =
        u.role === 'student' ? sp?.student_number : fp?.employee_number;
      return [fullName(u), idNum, u.email, sp?.program]
        .filter(Boolean)
        .join(' ')
        .toLowerCase()
        .includes(q);
    });
  }, [activeUsers, search, roleFilter]);

  async function loadIdStatuses() {
    const { data } = await supabase
      .from('library_id_applications')
      .select('user_id, status, notes, updated_at');
    const map = {};
    for (const row of data || []) {
      map[row.user_id] = row;
    }
    setIdApps(map);
  }

  useEffect(() => {
    loadIdStatuses();
  }, []);

  useEffect(() => {
    let active = true;
    async function loadPhoto() {
      setPhotoUrl(null);
      const path = selectedUser?.profile_photo_url;
      if (!path) return;
      try {
        const { data: blob, error } = await supabase.storage
          .from('library-id-photos')
          .download(path);
        if (!error && blob) {
          const reader = new FileReader();
          reader.onloadend = () => {
            if (active && typeof reader.result === 'string') {
              setPhotoUrl(reader.result);
            }
          };
          reader.readAsDataURL(blob);
          return;
        }
      } catch {
        // Fallback to signed URL
      }
      const { data } = await supabase.storage
        .from('library-id-photos')
        .createSignedUrl(path, 3600);
      if (active && data?.signedUrl) setPhotoUrl(data.signedUrl);
    }
    loadPhoto();
    return () => {
      active = false;
    };
  }, [selectedUser]);

  function handlePrintIdCard() {
    document.body.classList.add('printing-id-card');
    const cleanup = () => {
      document.body.classList.remove('printing-id-card');
      window.removeEventListener('afterprint', cleanup);
    };
    window.addEventListener('afterprint', cleanup);
    setTimeout(() => {
      window.print();
    }, 80);
  }

  async function updateIdStatus(userId, status) {
    setSavingStatus(true);
    try {
      const { error } = await supabase.rpc('set_library_id_status', {
        p_user_id: userId,
        p_status: status,
        p_notes: null,
      });
      if (error) throw error;
      notify(`Library ID status set to "${status.replaceAll('_', ' ')}".`);
      await loadIdStatuses();
    } catch (err) {
      notify(`Unable to update ID status: ${err.message || err}`);
    } finally {
      setSavingStatus(false);
    }
  }

  function getIdValue(user) {
    if (!user) return '';
    if (user.role === 'student') {
      return firstEmbedded(user.student_profiles)?.student_number || '';
    }
    return firstEmbedded(user.faculty_profiles)?.employee_number || '';
  }

  return (
    <div>
      <div className="card no-print">
        <h2 className="card-title">
          <BadgeCheck size={19} /> Library ID Barcode &amp; QR Generator
        </h2>
        <p style={{ fontSize: 13, color: 'var(--muted)', marginTop: 0 }}>
          Student barcodes are generated directly from their <strong>Student ID</strong> (Code 128). Faculty QR codes are generated from their <strong>Employee ID</strong>.
        </p>

        <div className="row">
          <div style={{ position: 'relative', flex: 1, minWidth: 240 }}>
            <Search
              size={16}
              style={{ position: 'absolute', left: 10, top: 11, color: '#94a3b8' }}
            />
            <input
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="Search Student ID, Employee ID, Name..."
              style={{ width: '100%', paddingLeft: 32 }}
            />
          </div>
          <select value={roleFilter} onChange={(e) => setRoleFilter(e.target.value)}>
            <option value="all">All Active Patrons</option>
            <option value="student">Students (Barcode)</option>
            <option value="faculty">Faculty (QR)</option>
          </select>
        </div>
      </div>

      <div className="charts-grid">
        <div className="card no-print">
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>ID Number</th>
                  <th>Name</th>
                  <th>Type</th>
                  <th>ID Status</th>
                  <th>Action</th>
                </tr>
              </thead>
              <tbody>
                {filtered.map((u) => {
                  const idVal = getIdValue(u);
                  const appStatus = idApps[u.id]?.status || 'not_requested';
                  return (
                    <tr key={u.id}>
                      <td>
                        <strong>{idVal || 'Missing ID'}</strong>
                      </td>
                      <td>{fullName(u)}</td>
                      <td>{u.role === 'student' ? 'Barcode' : 'QR Code'}</td>
                      <td>
                        <span className="pill pill-blue">
                          {appStatus.replaceAll('_', ' ')}
                        </span>
                      </td>
                      <td>
                        <button
                          type="button"
                          className="btn btn-sm"
                          disabled={!idVal}
                          onClick={() => setSelectedUser(u)}
                        >
                          Generate / Print
                        </button>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </div>

        <div className="card">
          <h3 className="card-title no-print">ID Card Preview</h3>
          {!selectedUser ? (
            <p className="no-print" style={{ color: 'var(--muted)', fontSize: 13 }}>
              Select a student or faculty member on the left to generate their Student ID Barcode or Faculty QR Card.
            </p>
          ) : (
            <div>
              {(() => {
                const isStudent = selectedUser.role === 'student';
                const sp = firstEmbedded(selectedUser.student_profiles);
                const fp = firstEmbedded(selectedUser.faculty_profiles);
                const idVal = getIdValue(selectedUser);

                return (
                  <div className="id-card-preview">
                    <div style={{ textAlign: 'center', borderBottom: '1px solid #cbd5e1', paddingBottom: 4 }}>
                      <div style={{ fontSize: 9, fontWeight: 700, color: 'var(--primary)' }}>
                        NORTH EASTERN MINDANAO STATE UNIVERSITY
                      </div>
                      <div style={{ fontSize: 8, color: '#475569' }}>
                        LIANGA CAMPUS • LIBRARY IDENTIFICATION CARD
                      </div>
                    </div>

                    <div className="row" style={{ margin: '8px 0', alignItems: 'flex-start', flexWrap: 'nowrap' }}>
                      <div
                        style={{
                          width: 72,
                          height: 72,
                          border: '1px solid #94a3b8',
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'center',
                          overflow: 'hidden',
                          flexShrink: 0,
                          fontSize: 9,
                          color: '#64748b',
                        }}
                      >
                        {photoUrl ? (
                          <img
                            src={photoUrl}
                            alt="1x1"
                            style={{ width: '100%', height: '100%', objectFit: 'cover' }}
                          />
                        ) : (
                          '1x1 PHOTO'
                        )}
                      </div>
                      <div style={{ fontSize: 11, lineHeight: 1.35 }}>
                        <div style={{ fontWeight: 700, fontSize: 12 }}>
                          {fullName(selectedUser).toUpperCase()}
                        </div>
                        <div style={{ color: 'var(--primary)', fontWeight: 700, fontSize: 10 }}>
                          {isStudent ? 'STUDENT' : 'FACULTY'}
                        </div>
                        {isStudent ? (
                          <>
                            <div>ID: <strong>{idVal}</strong></div>
                            <div>Course: {sp?.program || '—'}</div>
                            <div>Year: {sp?.year_level || '—'}</div>
                          </>
                        ) : (
                          <>
                            <div>Employee ID: <strong>{idVal}</strong></div>
                            <div>Position: {fp?.position || 'Faculty'}</div>
                          </>
                        )}
                        <div>Cell: {selectedUser.contact_number || '—'}</div>
                      </div>
                    </div>

                    <div style={{ textAlign: 'center' }}>
                      {isStudent ? (
                        <BarcodeSvg value={idVal} height={38} />
                      ) : (
                        <div>
                          <QrCanvas value={idVal} size={82} />
                          <div style={{ fontSize: 10, fontWeight: 700 }}>{idVal}</div>
                        </div>
                      )}
                    </div>
                  </div>
                );
              })()}

              <div className="no-print" style={{ marginTop: 14 }}>
                <div className="row" style={{ justifyContent: 'center', marginBottom: 10 }}>
                  <button
                    type="button"
                    className="btn"
                    onClick={handlePrintIdCard}
                  >
                    <Printer size={15} /> Print ID Card
                  </button>
                </div>
                <label className="field">
                  Update Pickup Status
                  <select
                    disabled={savingStatus}
                    value={idApps[selectedUser.id]?.status || 'pending'}
                    onChange={(e) => updateIdStatus(selectedUser.id, e.target.value)}
                  >
                    <option value="pending">Pending</option>
                    <option value="processing">For Processing / Printing</option>
                    <option value="ready_for_pickup">Ready for Pickup</option>
                    <option value="claimed">Claimed</option>
                    <option value="cancelled">Cancelled</option>
                  </select>
                </label>
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
