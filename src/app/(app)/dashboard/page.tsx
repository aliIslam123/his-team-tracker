"use client";
import Link from "next/link";
import { Plus } from "lucide-react";
import { Bar, BarChart, CartesianGrid, Cell, Legend, Pie, PieChart, ResponsiveContainer, Tooltip, XAxis, YAxis } from "recharts";
import { useLanguage } from "@/components/providers/language-provider";
import { useUser } from "@/components/providers/user-provider";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState, EscalationStatusBadge, FollowupStatusBadge, Loading, PageHeader, PointsBadge, ResultBadge, StatCard } from "@/components/shared";
import { useLoad } from "@/hooks/use-load";
import { getRepo } from "@/lib/repo";
import { OPEN_ESCALATION_STATUSES } from "@/lib/evaluation";
import { formatDate, formatDateTime, todayISO } from "@/lib/format";
import type { BedRecord, EscalationRecord, EvaluationRecord, FollowupRecord, UserAccount } from "@/lib/types";

const OPEN_FOLLOWUP = ["pending", "scheduled", "in_progress"];

type DashboardData = {
  evaluations: EvaluationRecord[];
  followups: FollowupRecord[];
  escalations: EscalationRecord[];
  beds: BedRecord[];
  users: UserAccount[];
};

export default function DashboardPage() {
  const { t, lang } = useLanguage();
  const { isManager, can, formHref, role, profile } = useUser();
  // أعضاء فريق العمل لا يرون أرقام المستشفى — صفحتهم تعرض عملهم الخاص فقط.
  const isMember = role === "member";

  const { data, loading, error } = useLoad<DashboardData>(async () => {
    const repo = getRepo();
    if (isMember) {
      const [evaluations, followups, beds] = await Promise.all([
        repo.listEvaluations(), repo.listFollowups(), repo.listBeds(),
      ]);
      return { evaluations, followups, escalations: [], beds, users: [] };
    }
    const [evaluations, followups, escalations, beds, users] = await Promise.all([
      repo.listEvaluations(), repo.listFollowups(), repo.listEscalations(), repo.listBeds(), repo.listUsers(),
    ]);
    return { evaluations, followups, escalations, beds, users };
  }, [isMember]);

  if (loading) return <Loading />;
  if (error || !data) return <p className="p-4 text-destructive">{t("error")}</p>;

  const { evaluations, followups, escalations, beds, users } = data;
  const positive = evaluations.filter((e) => e.points > 0).length;
  const negative = evaluations.filter((e) => e.points < 0).length;

  const today = todayISO();
  const openFollowups = followups.filter((f) => OPEN_FOLLOWUP.includes(f.status));
  const overdue = openFollowups.filter((f) => f.due_date < today).length;
  const openEscalations = escalations.filter((e) => (OPEN_ESCALATION_STATUSES as readonly string[]).includes(e.status));

  // الأسرّة: المريض المسجّل هو من له اسم منشور في متابعة الأسرّة (نفس تعريف مقارنة المستشفيات).
  const bedsRegistered = beds.filter((b) => !!b.patient_name?.trim()).length;
  const bedPct = beds.length ? Math.round((bedsRegistered / beds.length) * 100) : 0;
  const bedChart = [
    { name: t("dash_beds_registered"), value: bedsRegistered, fill: "#16a34a" },
    { name: t("comparison_awaiting_engineer"), value: beds.length - bedsRegistered, fill: "#ea580c" },
  ].filter((d) => d.value > 0);
  // فريق العمل = المهندسون (أعضاء + مشرفون) اللي ليهم يوزر في شاشة المستخدمون.
  const engineers = users.filter((u) => u.is_active !== false && (u.role === "member" || u.role === "supervisor"));
  const norm = (v: string) => v.trim().replace(/\s+/g, " ").toLowerCase();
  const bedsByEngineer = engineers
    .map((u) => ({
      name: u.full_name,
      beds: beds.filter((b) => !!b.patient_name?.trim() && norm(b.owner_name ?? "") === norm(u.full_name ?? "")).length,
    }))
    .filter((x) => x.beds > 0);

  if (isMember) {
    const myNames = [profile?.full_name, profile?.username].filter(Boolean).map((v) => v!.trim().toLowerCase());
    const myBeds = beds.filter((b) => {
      const owner = (b.owner_name ?? "").trim().toLowerCase();
      return !!owner && myNames.includes(owner);
    });
    return (
      <div className="mx-auto max-w-6xl space-y-6">
        <PageHeader
          title={t("dash_my_work")}
          actions={formHref ? <Link href={formHref}><Button variant="outline">{t("evaluation_form")}</Button></Link> : undefined}
        />

        <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
          <StatCard label={t("dash_my_evaluations")} value={evaluations.length} href="/history" />
          <StatCard label={t("dash_my_followups")} value={openFollowups.length} tone={overdue ? "warning" : "default"} hint={overdue ? `${t("overdue")}: ${overdue}` : undefined} href="/followups" />
          <StatCard label={t("dash_my_beds")} value={myBeds.length} href="/beds" />
          <StatCard label={t("dash_beds_registered")} value={myBeds.filter((b) => !!b.patient_name?.trim()).length} tone="success" href="/beds" />
        </div>

        <div className="grid gap-4 md:grid-cols-2">
          <Card>
            <CardHeader className="flex-row items-center justify-between space-y-0">
              <CardTitle>{t("upcoming_followups")}</CardTitle>
              <Link href="/followups" className="text-xs text-primary hover:underline">{t("view_all")}</Link>
            </CardHeader>
            <CardContent>
              {openFollowups.length === 0 ? <EmptyState /> : (
                <ul className="divide-y text-sm">
                  {openFollowups.slice(0, 6).map((f) => (
                    <li key={f.id} className="flex items-center justify-between gap-2 py-2">
                      <div className="min-w-0">
                        <Link href={`/staff/${f.staff_member_id}`} className="break-words font-medium hover:underline">{f.staff_name}</Link>
                        <p className="text-xs text-muted-foreground">{formatDate(f.due_date, lang)}</p>
                      </div>
                      <span className="shrink-0"><FollowupStatusBadge status={f.status} overdue={f.due_date < today} /></span>
                    </li>
                  ))}
                </ul>
              )}
            </CardContent>
          </Card>

          <Card>
            <CardHeader className="flex-row items-center justify-between space-y-0">
              <CardTitle>{t("dash_my_beds")}</CardTitle>
              <Link href="/beds" className="text-xs text-primary hover:underline">{t("view_all")}</Link>
            </CardHeader>
            <CardContent>
              {myBeds.length === 0 ? <EmptyState /> : (
                <ul className="divide-y text-sm">
                  {myBeds.slice(0, 8).map((b) => (
                    <li key={b.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
                      <span className="font-medium">{b.location} / {b.bed_no}</span>
                      <span className="min-w-0 break-words text-xs text-muted-foreground">{b.patient_name?.trim() || t("beds_no_patient")}</span>
                    </li>
                  ))}
                </ul>
              )}
            </CardContent>
          </Card>
        </div>

        <Card>
          <CardHeader className="flex-row items-center justify-between space-y-0">
            <CardTitle>{t("recent_evaluations")}</CardTitle>
            <Link href="/history" className="text-xs text-primary hover:underline">{t("view_all")}</Link>
          </CardHeader>
          <CardContent>
            {evaluations.length === 0 ? <EmptyState /> : (
              <ul className="divide-y text-sm">
                {evaluations.slice(0, 8).map((e) => (
                  <li key={e.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
                    <div>
                      <Link href={`/staff/${e.staff_member_id}`} className="font-medium hover:underline">{e.staff_name}</Link>
                      <p className="text-xs text-muted-foreground">{e.reporter_name} · {formatDateTime(e.created_at, lang)}</p>
                    </div>
                    <div className="flex items-center gap-2"><ResultBadge id={e.result} /><PointsBadge points={e.points} /></div>
                  </li>
                ))}
              </ul>
            )}
          </CardContent>
        </Card>
      </div>
    );
  }

  return (
    <div className="mx-auto max-w-6xl space-y-6">
      <PageHeader
        title={t("dashboard")}
        actions={
          <>
            {formHref && <Link href={formHref}><Button variant="outline">{t("evaluation_form")}</Button></Link>}
            {can("staff.manage") && <Link href="/staff/new"><Button><Plus className="h-4 w-4" />{t("add_staff")}</Button></Link>}
          </>
        }
      />

      <div className="grid grid-cols-2 gap-3 md:grid-cols-3 lg:grid-cols-6">
        <StatCard label={t("dash_engineers_total")} value={engineers.length} tone="info" href={can("users.manage") ? "/admin/users" : undefined} />
        <StatCard label={t("total_evaluations")} value={evaluations.length} href="/history" />
        <StatCard label={t("group_positive")} value={positive} tone="success" />
        <StatCard label={t("group_negative")} value={negative} tone="danger" />
        <StatCard label={t("followups_due")} value={openFollowups.length} tone={overdue ? "warning" : "default"} hint={overdue ? `${t("overdue")}: ${overdue}` : undefined} href="/followups" />
        {isManager && <StatCard label={t("escalation_drafts_pending")} value={openEscalations.length} tone={openEscalations.length ? "danger" : "default"} href="/escalations" />}
      </div>

      <Card>
        <CardHeader className="flex-row items-center justify-between space-y-0">
          <CardTitle>{t("dash_bed_registration")}</CardTitle>
          <Link href="/analytics#bed-registration" className="text-xs text-primary hover:underline">{t("view_all")}</Link>
        </CardHeader>
        <CardContent className="space-y-3">
          <div className="grid grid-cols-2 gap-3 text-sm sm:grid-cols-3">
            <div>
              <p className="text-xs text-muted-foreground">{t("beds_stat_total")}</p>
              <p className="mt-0.5 text-xl font-bold tabular-nums">{beds.length}</p>
            </div>
            <div>
              <p className="text-xs text-muted-foreground">{t("dash_beds_registered")}</p>
              <p className="mt-0.5 text-xl font-bold tabular-nums text-success">{bedsRegistered}</p>
            </div>
            <div>
              <p className="text-xs text-muted-foreground">{t("comparison_awaiting_engineer")}</p>
              <p className="mt-0.5 text-xl font-bold tabular-nums text-warning">{beds.length - bedsRegistered}</p>
            </div>
          </div>
          {bedChart.length === 0 ? <EmptyState /> : (
            <div className="relative mx-auto h-56 w-full max-w-sm" dir="ltr">
              <ResponsiveContainer width="100%" height="100%">
                <PieChart>
                  <Pie data={bedChart} dataKey="value" nameKey="name" innerRadius={60} outerRadius={90} paddingAngle={2} startAngle={90} endAngle={-270}>
                    {bedChart.map((d) => <Cell key={d.name} fill={d.fill} />)}
                  </Pie>
                  <Tooltip />
                  <Legend />
                </PieChart>
              </ResponsiveContainer>
              <div className="pointer-events-none absolute inset-0 flex flex-col items-center justify-center pb-8">
                <span className="text-2xl font-bold tabular-nums">{bedPct}%</span>
                <span className="text-xs text-muted-foreground">{t("dash_beds_registered")}</span>
              </div>
            </div>
          )}

          {bedsByEngineer.length > 0 && (
            <div className="space-y-2 border-t pt-3">
              <p className="text-sm font-medium">{t("dash_beds_by_engineer")}</p>
              <div dir="ltr" style={{ height: Math.max(160, bedsByEngineer.length * 36) }}>
                <ResponsiveContainer width="100%" height="100%">
                  <BarChart data={bedsByEngineer} layout="vertical" margin={{ left: 16 }}>
                    <CartesianGrid strokeDasharray="3 3" horizontal={false} />
                    <XAxis type="number" allowDecimals={false} />
                    <YAxis type="category" dataKey="name" width={110} tick={{ fontSize: 11 }} />
                    <Tooltip />
                    <Bar dataKey="beds" name={t("dash_beds_registered")} fill="#1e3a8a" radius={[0, 4, 4, 0]} />
                  </BarChart>
                </ResponsiveContainer>
              </div>
            </div>
          )}
        </CardContent>
      </Card>

      <div className="grid gap-4 md:grid-cols-2">
        <Card>
          <CardHeader className="flex-row items-center justify-between space-y-0">
            <CardTitle>{t("upcoming_followups")}</CardTitle>
            <Link href="/followups" className="text-xs text-primary hover:underline">{t("view_all")}</Link>
          </CardHeader>
          <CardContent>
            {openFollowups.length === 0 ? <EmptyState /> : (
              <ul className="divide-y text-sm">
                {openFollowups.slice(0, 6).map((f) => (
                  <li key={f.id} className="flex items-center justify-between gap-2 py-2">
                    <div className="min-w-0">
                      <Link href={`/staff/${f.staff_member_id}`} className="break-words font-medium hover:underline">{f.staff_name}</Link>
                      <p className="text-xs text-muted-foreground">{formatDate(f.due_date, lang)}</p>
                    </div>
                    <span className="shrink-0"><FollowupStatusBadge status={f.status} overdue={f.due_date < today} /></span>
                  </li>
                ))}
              </ul>
            )}
          </CardContent>
        </Card>

        {isManager && <Card>
          <CardHeader className="flex-row items-center justify-between space-y-0">
            <CardTitle>{t("escalations")}</CardTitle>
            <Link href="/escalations" className="text-xs text-primary hover:underline">{t("view_all")}</Link>
          </CardHeader>
          <CardContent>
            {openEscalations.length === 0 ? <EmptyState text={t("no_escalation")} /> : (
              <ul className="divide-y text-sm">
                {openEscalations.slice(0, 5).map((e) => (
                  <li key={e.id} className="flex items-center justify-between gap-2 py-2">
                    <Link href={`/escalations/${e.id}`} className="min-w-0 break-words font-medium hover:underline">{e.staff_name}</Link>
                    <span className="shrink-0"><EscalationStatusBadge status={e.status} /></span>
                  </li>
                ))}
              </ul>
            )}
          </CardContent>
        </Card>}
      </div>

      <Card>
        <CardHeader className="flex-row items-center justify-between space-y-0">
          <CardTitle>{t("recent_evaluations")}</CardTitle>
          <Link href="/history" className="text-xs text-primary hover:underline">{t("view_all")}</Link>
        </CardHeader>
        <CardContent>
          {evaluations.length === 0 ? <EmptyState /> : (
            <ul className="divide-y text-sm">
              {evaluations.slice(0, 8).map((e) => (
                <li key={e.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
                  <div>
                    <Link href={`/staff/${e.staff_member_id}`} className="font-medium hover:underline">{e.staff_name}</Link>
                    <p className="text-xs text-muted-foreground">{e.reporter_name} · {formatDateTime(e.created_at, lang)}</p>
                  </div>
                  <div className="flex items-center gap-2"><ResultBadge id={e.result} /><PointsBadge points={e.points} /></div>
                </li>
              ))}
            </ul>
          )}
        </CardContent>
      </Card>
    </div>
  );
}
