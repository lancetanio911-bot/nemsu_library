import React, { useState } from 'react';
import { Building2, Plus, Trash2 } from 'lucide-react';
import { supabase } from '../supabaseClient';

export default function DepartmentsPage({ departments, onReload, notify }) {
  const [newName, setNewName] = useState('');
  const [saving, setSaving] = useState(false);

  async function addDepartment(e) {
    e.preventDefault();
    if (!newName.trim()) return;
    setSaving(true);
    try {
      const { error } = await supabase
        .from('departments')
        .insert({ department_name: newName.trim() });
      if (error) throw error;
      setNewName('');
      notify('Department added.');
      onReload();
    } catch (err) {
      notify(`Unable to add department: ${err.message || err}`);
    } finally {
      setSaving(false);
    }
  }

  async function deleteDepartment(dept) {
    if (!window.confirm(`Delete department "${dept.department_name}"?`)) return;
    try {
      const { error } = await supabase
        .from('departments')
        .delete()
        .eq('id', dept.id);
      if (error) throw error;
      notify('Department deleted.');
      onReload();
    } catch (err) {
      notify(`Unable to delete: ${err.message || err}`);
    }
  }

  return (
    <div>
      <div className="card">
        <h2 className="card-title">
          <Building2 size={19} /> Departments (FM-LIBS-016)
        </h2>
        <form onSubmit={addDepartment} className="row">
          <input
            value={newName}
            onChange={(e) => setNewName(e.target.value)}
            placeholder="Add department (e.g. BEED, BSED-Science, BSCS...)"
            style={{ flex: 1, minWidth: 240 }}
          />
          <button type="submit" className="btn" disabled={saving}>
            <Plus size={15} /> Add Department
          </button>
        </form>
      </div>

      <div className="card">
        <table>
          <thead>
            <tr>
              <th>Department Name</th>
              <th style={{ width: 120 }}>Action</th>
            </tr>
          </thead>
          <tbody>
            {departments.map((d) => (
              <tr key={d.id}>
                <td>
                  <strong>{d.department_name}</strong>
                </td>
                <td>
                  <button
                    type="button"
                    className="btn btn-outline btn-sm"
                    style={{ color: 'var(--danger)' }}
                    onClick={() => deleteDepartment(d)}
                  >
                    <Trash2 size={13} /> Delete
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
