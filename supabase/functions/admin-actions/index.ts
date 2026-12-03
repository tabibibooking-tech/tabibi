import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceKey) {
    return json({ error: "Server environment is not configured" }, 500);
  }

  const authHeader = req.headers.get("Authorization");
  if (!authHeader?.startsWith("Bearer ")) return json({ error: "Authentication required" }, 401);

  const userClient = createClient(url, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: userData, error: userError } = await userClient.auth.getUser();
  if (userError || !userData.user) return json({ error: "Invalid session" }, 401);

  const adminClient = createClient(url, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: profile, error: profileError } = await adminClient
    .from("profiles").select("role").eq("id", userData.user.id).maybeSingle();
  if (profileError) return json({ error: "Unable to verify permissions" }, 500);
  if (profile?.role !== "admin") return json({ error: "Administrator permission required" }, 403);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "Invalid JSON body" }, 400);
  }

  const action = body.action;
  const doctorId = typeof body.doctor_id === "string" ? body.doctor_id : "";
  if (!doctorId || !/^[0-9a-f-]{36}$/i.test(doctorId)) {
    return json({ error: "A valid doctor_id is required" }, 400);
  }

  if (action === "approve_doctor") {
    const { data: verification, error: verificationError } = await adminClient
      .from("doctor_verification")
      .select("doctor_id, verification_status")
      .eq("doctor_id", doctorId)
      .maybeSingle();
    if (verificationError) return json({ error: verificationError.message }, 500);
    if (!verification || verification.verification_status !== "pending_review") {
      return json({ error: "A pending license verification record is required" }, 409);
    }
    const { error: doctorError } = await adminClient.from("doctors")
      .update({ review_status: "approved", reviewed_at: new Date().toISOString() })
      .eq("id", doctorId);
    if (doctorError) return json({ error: doctorError.message }, 400);
    const { error: verifyError } = await adminClient.from("doctor_verification")
      .update({ verification_status: "approved", reviewed_at: new Date().toISOString() })
      .eq("doctor_id", doctorId);
    if (verifyError) return json({ error: verifyError.message }, 400);
    const { error: subscriptionError } = await adminClient.from("subscriptions")
      .upsert({ doctor_id: doctorId, status: "pending_activation", monthly_price_egp: 150 }, { onConflict: "doctor_id", ignoreDuplicates: true });
    if (subscriptionError) return json({ error: subscriptionError.message }, 400);
    await adminClient.from("subscription_events").insert({
      doctor_id: doctorId, event_type: "doctor_approved", actor_id: userData.user.id,
    });
    return json({ success: true, message: "Doctor approved; trial has not started yet." });
  }

  if (action === "activate_trial") {
    const { data: doctor, error: doctorError } = await adminClient.from("doctors")
      .select("id, review_status").eq("id", doctorId).maybeSingle();
    if (doctorError) return json({ error: doctorError.message }, 500);
    if (!doctor || doctor.review_status !== "approved") {
      return json({ error: "Doctor must be approved before activation" }, 409);
    }
    const { data: existing, error: existingError } = await adminClient.from("subscriptions")
      .select("status, trial_started_at").eq("doctor_id", doctorId).maybeSingle();
    if (existingError) return json({ error: existingError.message }, 500);
    if (!existing) return json({ error: "Subscription record not found" }, 404);
    if (existing.trial_started_at) return json({ error: "Trial was already activated and cannot be restarted" }, 409);

    const now = new Date();
    const trialEnd = new Date(now);
    trialEnd.setMonth(trialEnd.getMonth() + 3);
    const { error } = await adminClient.from("subscriptions").update({
      status: "trialing",
      trial_started_at: now.toISOString(),
      trial_ends_at: trialEnd.toISOString(),
      activated_by: userData.user.id,
      monthly_price_egp: 150,
    }).eq("doctor_id", doctorId);
    if (error) return json({ error: error.message }, 400);
    await adminClient.from("subscription_events").insert({
      doctor_id: doctorId, event_type: "trial_activated",
      details: { trial_started_at: now.toISOString(), trial_ends_at: trialEnd.toISOString() },
      actor_id: userData.user.id,
    });
    return json({ success: true, trial_ends_at: trialEnd.toISOString() });
  }

  if (action === "record_monthly_payment") {
    const { data: subscription, error: subError } = await adminClient.from("subscriptions")
      .select("paid_through, trial_started_at").eq("doctor_id", doctorId).maybeSingle();
    if (subError) return json({ error: subError.message }, 500);
    if (!subscription) return json({ error: "Subscription record not found" }, 404);
    if (!subscription.trial_started_at) return json({ error: "Trial must be activated first" }, 409);
    const base = subscription.paid_through && new Date(subscription.paid_through) > new Date()
      ? new Date(subscription.paid_through) : new Date();
    const paidThrough = new Date(base);
    paidThrough.setMonth(paidThrough.getMonth() + 1);
    const { error } = await adminClient.from("subscriptions").update({
      status: "active", paid_through: paidThrough.toISOString(), grace_ends_at: null,
    }).eq("doctor_id", doctorId);
    if (error) return json({ error: error.message }, 400);
    await adminClient.from("subscription_events").insert({
      doctor_id: doctorId, event_type: "monthly_payment_recorded",
      details: { paid_through: paidThrough.toISOString(), amount_egp: 150 },
      actor_id: userData.user.id,
    });
    return json({ success: true, paid_through: paidThrough.toISOString() });
  }

  if (action === "suspend_doctor") {
    const { error } = await adminClient.from("doctors").update({
      review_status: "suspended",
    }).eq("id", doctorId);
    if (error) return json({ error: error.message }, 400);
    await adminClient.from("subscription_events").insert({
      doctor_id: doctorId, event_type: "doctor_suspended", actor_id: userData.user.id,
    });
    return json({ success: true });
  }

  return json({ error: "Unsupported action" }, 400);
});
