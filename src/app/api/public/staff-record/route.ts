import { NextRequest, NextResponse } from "next/server";
import { serviceClient } from "@/lib/server/admin";

export const dynamic = "force-dynamic";

/**
 * GET /api/public/staff-record?slug=<hospital_slug>&staffId=<uuid>
 *
 * Returns a staff member's evaluation summary and recent evaluation history,
 * strictly scoped to the hospital identified by `slug` (no login required).
 */
export async function GET(req: NextRequest) {
  try {
    const slug = req.nextUrl.searchParams.get("slug")?.trim() ?? "";
    const staffId = req.nextUrl.searchParams.get("staffId")?.trim() ?? "";

    if (!slug || !staffId) {
      return NextResponse.json({ error: "Missing slug or staffId" }, { status: 400 });
    }

    const svc = serviceClient();

    const { data: hospital, error: hErr } = await svc
      .from("hospitals")
      .select("id, name, is_active")
      .eq("slug", slug)
      .maybeSingle();

    if (hErr || !hospital || !(hospital as { is_active: boolean }).is_active) {
      return NextResponse.json({ error: "Hospital not found" }, { status: 404 });
    }

    const hospitalId = (hospital as { id: string }).id;

    const { data: staff, error: sErr } = await svc
      .from("staff_members")
      .select("id, full_name, job_type, his_user_id, registration_status, manual_score")
      .eq("id", staffId)
      .eq("hospital_id", hospitalId)
      .maybeSingle();

    if (sErr || !staff) {
      return NextResponse.json({ error: "Staff not found" }, { status: 404 });
    }

    const { data: logs, error: lErr } = await svc
      .from("interactions")
      .select("id, outcome, eligible_points, notes, reporter_name, created_at")
      .eq("staff_member_id", staffId)
      .eq("interaction_type", "evaluation")
      .order("created_at", { ascending: false })
      .limit(20);

    if (lErr) {
      return NextResponse.json({ error: "Failed to load record" }, { status: 500 });
    }

    const list = (logs ?? []) as {
      id: string;
      outcome: string;
      eligible_points: number;
      notes: string | null;
      reporter_name: string;
      created_at: string;
    }[];

    const totalPoints = list.reduce((sum, r) => sum + (Number(r.eligible_points) || 0), 0);
    const positiveCount = list.filter((r) => (Number(r.eligible_points) || 0) > 0).length;
    const negativeCount = list.filter((r) => (Number(r.eligible_points) || 0) < 0).length;

    return NextResponse.json({
      staff,
      summary: {
        total: list.length,
        positiveCount,
        negativeCount,
        totalPoints,
      },
      evaluations: list,
    });
  } catch (err) {
    return NextResponse.json({ error: String(err) }, { status: 500 });
  }
}
