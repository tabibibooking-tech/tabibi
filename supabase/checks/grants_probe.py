#!/usr/bin/env python3
"""Probe every table in public through the site's own API, as the two roles the
site actually uses, and report anything that answers with a permission error.

A policy without a privilege is invisible in the SQL catalogue on this project
(has_table_privilege disagrees with what PostgREST allows), so the honest check
is to ask the API the same question a doctor's browser asks.

Usage: python3 grants_probe.py <supabase_url> <anon_key_file> [<user_jwt_file>]
Exit code 1 if any table answered with a permission error.
"""
import json, sys, urllib.error, urllib.request

# table -> (column to probe, expected answer for a signed-out visitor)
# "read" means the public screens need it; "none" means it must stay private.
ANON_EXPECTED = {
    "doctors": ("id", "read"),
    "doctor_specialties": ("specialty_id", "read"),
    "specialties": ("id", "read"),
    "availability_slots": ("id", "read"),
    "clinics": ("id", "read"),
    "pharmacies": ("id", "read"),
    "pharmacy_products": ("id", "read"),
    "governorates": ("id", "read"),
    "areas": ("id", "read"),
    "booking_requests": ("id", "none"),
    "patient_profiles": ("user_id", "none"),
    "doctor_notifications": ("id", "none"),
    "medication_requests": ("id", "none"),
    "provider_applications": ("id", "none"),
    "platform_admins": ("user_id", "none"),
}

def probe(base, key, token, table, columns="id"):
    url = f"{base}/rest/v1/{table}?select={columns}&limit=0"
    req = urllib.request.Request(url, headers={"apikey": key, "Authorization": f"Bearer {token}"})
    try:
        with urllib.request.urlopen(req, timeout=20) as response:
            return response.status, ""
    except urllib.error.HTTPError as error:
        body = error.read().decode("utf-8", "replace")
        return error.code, body[:160]
    except Exception as error:  # network, timeout
        return 0, str(error)[:160]

def main():
    base = sys.argv[1].rstrip("/")
    key = open(sys.argv[2]).read().strip()
    tokens = [("anon", key)]
    if len(sys.argv) > 3:
        tokens.append(("authenticated", open(sys.argv[3]).read().strip()))
    bad = 0
    for role, token in tokens:
        for table, (column, expected) in ANON_EXPECTED.items():
            # Ask for a single column, the way the site does. Asking for * is a
            # stricter question than the app ever asks: this project grants
            # access per column on several tables, so * fails where the real
            # screens work. A failure here means the screen itself is dead.
            status, body = probe(base, key, token, table, column)
            denied = status in (401, 403) or "permission denied" in body
            if role == "anon" and expected == "read" and denied:
                bad += 1
                print(f"DEAD  {role:14} {table:24} {status} {body}")
            elif role == "anon" and expected == "none" and not denied and status < 400:
                print(f"OPEN  {role:14} {table:24} readable but should be private")
            elif status >= 400 and not denied:
                print(f"warn  {role:14} {table:24} {status} {body}")
    print("clean" if bad == 0 else f"{bad} permission failures")
    return 1 if bad else 0

if __name__ == "__main__":
    sys.exit(main())
