import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { ...corsHeaders, "Content-Type": "application/json" },
});

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceKey) return json({ error: "Server environment is not configured" }, 500);

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return json({ error: "Authentication required" }, 401);

  const userClient = createClient(url, anonKey, { global: { headers: { Authorization: authorization } } });
  const { data: authData, error: authError } = await userClient.auth.getUser();
  if (authError || !authData.user) return json({ error: "Invalid session" }, 401);

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const appointmentId = typeof body.appointment_id === "string" ? body.appointment_id : "";
  const decision = body.decision;
  if (!/^[0-9a-f-]{36}$/i.test(appointmentId)) return json({ error: "A valid appointment_id is required" }, 400);
  if (decision !== "confirm" && decision !== "cancel") return json({ error: "decision must be confirm or cancel" }, 400);

  const db = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: doctor, error: doctorError } = await db.from("doctors")
    .select("id").eq("id", authData.user.id).maybeSingle();
  if (doctorError) return json({ error: "Unable to verify doctor account" }, 500);
  if (!doctor) return json({ error: "Doctor account required" }, 403);

  const { data: appointment, error: appointmentError } = await db.from("appointments")
    .select("id, doctor_id, status").eq("id", appointmentId).maybeSingle();
  if (appointmentError) return json({ error: "Unable to load appointment" }, 500);
  if (!appointment || appointment.doctor_id !== doctor.id) return json({ error: "Appointment not found" }, 404);
  if (appointment.status !== "requested") return json({ error: "Only requested appointments can be changed" }, 409);

  const nextStatus = decision === "confirm" ? "confirmed" : "cancelled";
  const { data: updated, error: updateError } = await db.from("appointments")
    .update({ status: nextStatus })
    .eq("id", appointmentId)
    .eq("doctor_id", doctor.id)
    .eq("status", "requested")
    .select("id, status").maybeSingle();
  if (updateError) return json({ error: updateError.message }, 400);
  if (!updated) return json({ error: "Appointment was changed by another request; refresh and retry" }, 409);
  return json({ success: true, appointment: updated });
});
