"use client";

import { useState } from "react";

export default function Register() {
  const [form, setForm] = useState({ email: "", password: "", name: "", role: "CLIENT", handle: "" });
  const [msg, setMsg] = useState("");

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    const r = await fetch("/api/auth/register", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify(form),
    });
    const d = await r.json();
    if (d.ok) window.location.href = d.role === "MENTOR" ? "/mentor" : "/client";
    else setMsg(d.error || "Registration failed");
  }

  return (
    <div style={{ maxWidth: 420, margin: "40px auto" }}>
      <h1>Create account</h1>
      <form className="card" onSubmit={submit}>
        <label>I am a…</label>
        <select value={form.role} onChange={(e) => setForm({ ...form, role: e.target.value })}>
          <option value="CLIENT">Client — I want to subscribe to strategies</option>
          <option value="MENTOR">Mentor — I want to sell my strategy</option>
        </select>
        <label>Name</label>
        <input value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} />
        {form.role === "MENTOR" && (
          <>
            <label>Public handle</label>
            <input value={form.handle} onChange={(e) => setForm({ ...form, handle: e.target.value })} placeholder="your-strategy-brand" />
          </>
        )}
        <label>Email</label>
        <input value={form.email} onChange={(e) => setForm({ ...form, email: e.target.value })} type="email" required />
        <label>Password (min 8 chars)</label>
        <input value={form.password} onChange={(e) => setForm({ ...form, password: e.target.value })} type="password" required />
        <button className="btn" type="submit">Create account</button>
        <p className="muted">{msg}</p>
      </form>
    </div>
  );
}
