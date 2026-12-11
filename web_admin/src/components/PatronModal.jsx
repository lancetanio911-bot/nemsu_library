import React, { useEffect, useState } from 'react';
import { firstEmbedded, supabase } from '../supabaseClient';

const DEFAULT_COURSES = [
  'BEED',
  'BSED-Science',
  'BSES',
  'BSBA-FM & BE',
  'BSCS',
  'BSHM',
  'BSFI',
  'BSMB',
];

export default function PatronModal({
  open,
  departments,
  existingUser,
  onClose,
  onSaved,
  notify,
}) {
  const isEditing = Boolean(existingUser);
  const [role, setRole] = useState('student');
  const [idNumber, setIdNumber] = useState('');
  const [lastName, setLastName] = useState('');
  const [firstName, setFirstName] = useState('');
  const [middleName, setMiddleName] = useState('');
  const [nickname, setNickname] = useState('');
  const [gender, setGender] = useState('');
  const [departmentId, setDepartmentId] = useState('');
  const [course, setCourse] = useState('');
  const [address, setAddress] = useState('');
  const [cellNo, setCellNo] = useState('');
  const [birthDate, setBirthDate] = useState('');
  const [yearLevel, setYearLevel] = useState('1');
  const [contactPerson, setContactPerson] = useState('');
  const [contactPersonCell, setContactPersonCell] = useState('');
  const [email, setEmail] = useState('');
  const [username, setUsername] = useState('');
  const [position, setPosition] = useState('');
  const [photoFile, setPhotoFile] = useState(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!open) return;
    setPhotoFile(null);
    if (!existingUser) {
      setRole('student');
      setIdNumber('');
      setLastName('');
      setFirstName('');
      setMiddleName('');
      setNickname('');
      setGender('');
      setDepartmentId('');
      setCourse('');
      setAddress('');
      setCellNo('');
      setBirthDate('');
      setYearLevel('1');
      setContactPerson('');
      setContactPersonCell('');
      setEmail('');
      setUsername('');
      setPosition('');
      return;
    }

    const r = existingUser.role === 'faculty' ? 'faculty' : 'student';
    setRole(r);
    setLastName(existingUser.last_name || '');
    setFirstName(existingUser.first_name || '');
    setMiddleName(existingUser.middle_name || '');
    setCellNo(existingUser.contact_number || '');
    setEmail(existingUser.email || '');
    setUsername(existingUser.username || '');
    setDepartmentId(existingUser.department_id ? String(existingUser.department_id) : '');

    if (r === 'student') {
      const sp = firstEmbedded(existingUser.student_profiles) || {};
      setIdNumber(sp.student_number || '');
      setNickname(sp.nickname || '');
      setGender(sp.gender || '');
      setCourse(sp.program || '');
      setAddress(sp.home_address || '');
      setBirthDate(sp.date_of_birth || '');
      setYearLevel(String(Math.min(4, Math.max(1, Number(sp.year_level) || 1))));
      setContactPerson(sp.emergency_contact_name || '');
      setContactPersonCell(sp.emergency_contact_number || '');
      setPosition('');
    } else {
      const fp = firstEmbedded(existingUser.faculty_profiles) || {};
      setIdNumber(fp.employee_number || '');
      setPosition(fp.position || '');
    }
  }, [open, existingUser]);

  if (!open) return null;

  const isStudent = role === 'student';

  function handleDepartmentChange(val) {
    setDepartmentId(val);
    const dept = departments.find((d) => String(d.id) === val);
    if (dept && isStudent && !course) {
      if (DEFAULT_COURSES.includes(dept.department_name)) {
        setCourse(dept.department_name);
      }
    }
  }

  async function uploadPhoto(uid) {
    if (!photoFile) return null;
    const ext = (photoFile.name.split('.').pop() || 'jpg').toLowerCase();
    const path = `${uid}/profile_${Date.now()}.${ext}`;
    const { error } = await supabase.storage
      .from('library-id-photos')
      .upload(path, photoFile, { upsert: true });
    if (error) throw error;
    return path;
  }

  async function handleSubmit(e) {
    e.preventDefault();
    if (!idNumber.trim() || !lastName.trim() || !firstName.trim()) {
      notify('ID, Last Name, and First Name are required.');
      return;
    }
    if (isStudent && !course.trim()) {
      notify('Course / Department is required for students.');
      return;
    }

    setSaving(true);
    try {
      let resolvedDeptId = departmentId ? Number(departmentId) : null;
      if (!resolvedDeptId && isStudent && course.trim()) {
        const match = departments.find(
          (d) => d.department_name.toLowerCase() === course.trim().toLowerCase(),
        );
        if (match) resolvedDeptId = match.id;
      }
      if (!resolvedDeptId && !isStudent) {
        const facultyDept = departments.find(
          (d) => d.department_name.toUpperCase() === 'FACULTY',
        );
        if (facultyDept) resolvedDeptId = facultyDept.id;
      }

      if (isStudent) {
        const params = {
          p_student_number: idNumber.trim(),
          p_last_name: lastName.trim(),
          p_first_name: firstName.trim(),
          p_program: course.trim(),
          p_year_level: Number(yearLevel) || 1,
          p_department_id: resolvedDeptId,
          p_middle_name: middleName.trim() || null,
          p_nickname: nickname.trim() || null,
          p_gender: gender || null,
          p_home_address: address.trim() || null,
          p_contact_number: cellNo.trim() || null,
          p_date_of_birth: birthDate || null,
          p_emergency_contact_name: contactPerson.trim() || null,
          p_emergency_contact_number: contactPersonCell.trim() || null,
          p_email: email.trim() || null,
          p_username: username.trim() || null,
        };

        if (isEditing) {
          const { error } = await supabase.rpc('admin_update_student_patron', {
            p_user_id: existingUser.id,
            ...params,
          });
          if (error) throw error;
          const photoPath = await uploadPhoto(existingUser.id);
          if (photoPath) {
            await supabase
              .from('user_profiles')
              .update({ profile_photo_url: photoPath })
              .eq('id', existingUser.id);
          }
        } else {
          const { data: newUid, error } = await supabase.rpc(
            'admin_create_student_patron',
            params,
          );
          if (error) throw error;
          if (newUid) {
            const photoPath = await uploadPhoto(newUid);
            if (photoPath) {
              await supabase
                .from('user_profiles')
                .update({ profile_photo_url: photoPath })
                .eq('id', newUid);
            }
          }
        }
      } else {
        const params = {
          p_employee_number: idNumber.trim(),
          p_last_name: lastName.trim(),
          p_first_name: firstName.trim(),
          p_middle_name: middleName.trim() || null,
          p_position: position.trim() || null,
          p_department_id: resolvedDeptId,
          p_contact_number: cellNo.trim() || null,
          p_email: email.trim() || null,
          p_username: username.trim() || null,
        };

        if (isEditing) {
          const { error } = await supabase.rpc('admin_update_faculty_patron', {
            p_user_id: existingUser.id,
            ...params,
          });
          if (error) throw error;
          const photoPath = await uploadPhoto(existingUser.id);
          if (photoPath) {
            await supabase
              .from('user_profiles')
              .update({ profile_photo_url: photoPath })
              .eq('id', existingUser.id);
          }
        } else {
          const { data: newUid, error } = await supabase.rpc(
            'admin_create_faculty_patron',
            params,
          );
          if (error) throw error;
          if (newUid) {
            const photoPath = await uploadPhoto(newUid);
            if (photoPath) {
              await supabase
                .from('user_profiles')
                .update({ profile_photo_url: photoPath })
                .eq('id', newUid);
            }
          }
        }
      }

      notify(isEditing ? 'Patron updated.' : 'Patron added.');
      onSaved();
      onClose();
    } catch (err) {
      notify(`Unable to save patron: ${err.message || err}`);
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-box" onClick={(e) => e.stopPropagation()}>
        <div className="row" style={{ justifyContent: 'space-between', marginBottom: 14 }}>
          <h2 style={{ margin: 0, color: 'var(--primary)', fontSize: 18 }}>
            {isEditing
              ? `Edit ${isStudent ? 'Student' : 'Faculty'} Patron`
              : 'Add New Patron (Library Patron Information)'}
          </h2>
          <button type="button" className="btn btn-outline btn-sm" onClick={onClose}>
            Close
          </button>
        </div>

        <form onSubmit={handleSubmit}>
          {!isEditing && (
            <div className="row" style={{ marginBottom: 14 }}>
              <button
                type="button"
                className={`btn ${isStudent ? '' : 'btn-outline'}`}
                onClick={() => setRole('student')}
              >
                Student
              </button>
              <button
                type="button"
                className={`btn ${!isStudent ? '' : 'btn-outline'}`}
                onClick={() => setRole('faculty')}
              >
                Faculty
              </button>
            </div>
          )}

          <div className="grid-2">
            <label className="field">
              {isStudent ? 'STUDENT ID *' : 'EMPLOYEE ID *'}
              <input
                value={idNumber}
                onChange={(e) => setIdNumber(e.target.value)}
                placeholder={isStudent ? 'e.g. 1002911' : 'e.g. FAC-001'}
                required
              />
            </label>
            <label className="field">
              1x1 PHOTO (OPTIONAL)
              <input
                type="file"
                accept="image/png,image/jpeg,image/webp"
                onChange={(e) => setPhotoFile(e.target.files?.[0] || null)}
              />
            </label>
          </div>

          <div className="grid-3" style={{ marginTop: 10 }}>
            <label className="field">
              LAST NAME *
              <input
                value={lastName}
                onChange={(e) => setLastName(e.target.value)}
                required
              />
            </label>
            <label className="field">
              FIRST NAME *
              <input
                value={firstName}
                onChange={(e) => setFirstName(e.target.value)}
                required
              />
            </label>
            <label className="field">
              MIDDLE NAME
              <input
                value={middleName}
                onChange={(e) => setMiddleName(e.target.value)}
              />
            </label>
          </div>

          {isStudent ? (
            <>
              <div className="grid-3" style={{ marginTop: 10 }}>
                <label className="field">
                  NICK NAME
                  <input
                    value={nickname}
                    onChange={(e) => setNickname(e.target.value)}
                  />
                </label>
                <label className="field">
                  GENDER
                  <select value={gender} onChange={(e) => setGender(e.target.value)}>
                    <option value="">Select...</option>
                    <option value="Male">Male</option>
                    <option value="Female">Female</option>
                    <option value="Other">Other</option>
                  </select>
                </label>
                <label className="field">
                  YEAR LEVEL
                  <select
                    value={yearLevel}
                    onChange={(e) => setYearLevel(e.target.value)}
                  >
                    <option value="1">1st Year</option>
                    <option value="2">2nd Year</option>
                    <option value="3">3rd Year</option>
                    <option value="4">4th Year</option>
                  </select>
                </label>
              </div>

              <div className="grid-2" style={{ marginTop: 10 }}>
                <label className="field">
                  DEPARTMENT (REPORT GROUP)
                  <select
                    value={departmentId}
                    onChange={(e) => handleDepartmentChange(e.target.value)}
                  >
                    <option value="">Auto / Select Department</option>
                    {departments
                      .filter(
                        (d) =>
                          !['FACULTY', 'VISITOR'].includes(
                            d.department_name.toUpperCase(),
                          ),
                      )
                      .map((d) => (
                        <option key={d.id} value={d.id}>
                          {d.department_name}
                        </option>
                      ))}
                  </select>
                </label>
                <label className="field">
                  COURSE *
                  <input
                    list="nemsu-courses"
                    value={course}
                    onChange={(e) => setCourse(e.target.value)}
                    placeholder="e.g. BSCS"
                    required
                  />
                  <datalist id="nemsu-courses">
                    {DEFAULT_COURSES.map((c) => (
                      <option key={c} value={c} />
                    ))}
                  </datalist>
                </label>
              </div>

              <div className="grid-2" style={{ marginTop: 10 }}>
                <label className="field">
                  ADDRESS
                  <input
                    value={address}
                    onChange={(e) => setAddress(e.target.value)}
                    placeholder="Barangay, Municipality, Province"
                  />
                </label>
                <label className="field">
                  BIRTH DATE
                  <input
                    type="date"
                    value={birthDate}
                    onChange={(e) => setBirthDate(e.target.value)}
                  />
                </label>
              </div>

              <div className="grid-2" style={{ marginTop: 10 }}>
                <label className="field">
                  CONTACT PERSON
                  <input
                    value={contactPerson}
                    onChange={(e) => setContactPerson(e.target.value)}
                  />
                </label>
                <label className="field">
                  CONTACT PERSON CELL NO.
                  <input
                    value={contactPersonCell}
                    onChange={(e) => setContactPersonCell(e.target.value)}
                    placeholder="09XXXXXXXXX"
                  />
                </label>
              </div>
            </>
          ) : (
            <div className="grid-2" style={{ marginTop: 10 }}>
              <label className="field">
                POSITION
                <input
                  value={position}
                  onChange={(e) => setPosition(e.target.value)}
                  placeholder="e.g. Instructor I"
                />
              </label>
              <label className="field">
                DEPARTMENT
                <select
                  value={departmentId}
                  onChange={(e) => setDepartmentId(e.target.value)}
                >
                  <option value="">FACULTY (Default)</option>
                  {departments.map((d) => (
                    <option key={d.id} value={d.id}>
                      {d.department_name}
                    </option>
                  ))}
                </select>
              </label>
            </div>
          )}

          <div className="grid-3" style={{ marginTop: 10 }}>
            <label className="field">
              CELL NO.
              <input
                value={cellNo}
                onChange={(e) => setCellNo(e.target.value)}
                placeholder="09XXXXXXXXX"
              />
            </label>
            <label className="field">
              EMAIL ADD
              <input
                type="email"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
              />
            </label>
            <label className="field">
              USERNAME
              <input
                value={username}
                onChange={(e) => setUsername(e.target.value)}
              />
            </label>
          </div>

          <div className="row" style={{ justifyContent: 'flex-end', marginTop: 18 }}>
            <button type="button" className="btn btn-outline" onClick={onClose}>
              Cancel
            </button>
            <button type="submit" className="btn" disabled={saving}>
              {saving ? 'Saving...' : isEditing ? 'Save Changes' : 'Add Patron'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}
