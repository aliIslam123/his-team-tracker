import { NextRequest, NextResponse } from "next/server";

export const dynamic = "force-dynamic";

interface BedRecord {
  bed_no: string;
  location: string;
  patient_name?: string;
  notes?: string;
  tasks?: Record<string, unknown>;
  hospital_id: string;
}

/**
 * POST /api/import-beds-from-his
 *
 * Receives an array of bed records scraped from holoolhis.docuin.com
 * and upserts them into the bed_followups table using the service-role key.
 *
 * Body: { beds: BedRecord[], secret: string }
 *
 * Returns: { imported: number, errors: any[] }
 */
export async function POST(req: NextRequest) {
  try {
    const body = await req.json();

    // Simple shared secret to prevent public abuse
    const expectedSecret = process.env.IMPORT_BEDS_SECRET ?? "his-import-2024";
    if (body.secret !== expectedSecret) {
      return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
    }

    const beds: BedRecord[] = body.beds;
    if (!Array.isArray(beds) || beds.length === 0) {
      return NextResponse.json({ error: "No beds provided" }, { status: 400 });
    }

    const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL;
    const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY;

    if (!supabaseUrl || !serviceRoleKey) {
      return NextResponse.json(
        { error: "Supabase not configured" },
        { status: 500 }
      );
    }

    const parseBedInt = (val: unknown): number => {
      if (typeof val === "number" && Number.isFinite(val)) return Math.round(val);
      const str = String(val ?? "").trim();
      const m = str.match(/\d+$/);
      if (m) return parseInt(m[0], 10);
      const anyNum = str.match(/\d+/);
      if (anyNum) return parseInt(anyNum[0], 10);
      return 1;
    };

    // Upsert all beds — on conflict (hospital_id, location, bed_no) update patient_name + notes
    const res = await fetch(
      `${supabaseUrl}/rest/v1/bed_followups?on_conflict=hospital_id,location,bed_no`,
      {
        method: "POST",
        headers: {
          apikey: serviceRoleKey,
          Authorization: `Bearer ${serviceRoleKey}`,
          "Content-Type": "application/json",
          Prefer: "resolution=merge-duplicates,return=representation",
        },
        body: JSON.stringify(
          beds.map((b) => ({
            hospital_id: b.hospital_id,
            location: b.location || "General",
            bed_no: parseBedInt(b.bed_no),
            patient_name: b.patient_name ?? "",
            notes: b.notes ?? "",
            tasks: b.tasks ?? {},
          }))
        ),
      }
    );

    if (!res.ok) {
      const err = await res.text();
      return NextResponse.json(
        { error: "Supabase error", detail: err },
        { status: 502 }
      );
    }

    const data = await res.json();
    return NextResponse.json({ imported: data.length, beds: data });
  } catch (err: unknown) {
    return NextResponse.json(
      { error: "Internal error", detail: String(err) },
      { status: 500 }
    );
  }
}

// Allow OPTIONS for browser CORS preflight from bookmarklet origin
export async function OPTIONS() {
  return new NextResponse(null, {
    status: 204,
    headers: {
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
      "Access-Control-Allow-Headers": "Content-Type",
    },
  });
}
