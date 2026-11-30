"use client";
import { useEffect, useMemo, useRef, useState } from "react";
import { RefreshCw } from "lucide-react";
import { Bar, BarChart, CartesianGrid, Cell, Legend, Pie, PieChart, ResponsiveContainer, Tooltip, XAxis, YAxis } from "recharts";
import { useLanguage } from "@/components/providers/language-provider";
import { createClient } from "@/lib/supabase/client";
import { formatDateTime } from "@/lib/format";
import { useUser } from "@/components/providers/user-provider";
import { isGroupComplete } from "@/lib/beds";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState, Loading, PageHeader, StatCard } from "@/components/shared";
import { useLoad } from "@/hooks/use-load";
import { getRepo } from "@/lib/repo";

const COLORS = { primary: "#1e3a8a", success: "#16a34a", danger: "#dc2626", warning: "#ea580c", info: "#0284c7", muted: "#94a3b8" };

/** Day key in Egypt time; a new analytics day starts at 12:00 Cairo time. */
function egyptDay(iso: string | Date): string {
  const d = iso instanceof Date ? iso : new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Africa/Cairo", year: "numeric", month: "2-digit", day: "2-digit",
    hour: "2-digit", hourCycle: "h23",
  }).formatToParts(d);
  const get = (type: string) => parts.find((p) => p.type === type)?.value ?? "";
  const date = `${get("year")}-${get("month")}-${get("day")}`;
  if (Number(get("hour")) >= 12) return date;
  const prev = new Date(`${date}T12:00:00Z`);
  prev.setUTCDate(prev.getUTCDate() - 1);
  return prev.toISOString().slice(0, 10);
}

function Chart({ children, height = 288 }: { children: React.ReactElement; height?: number }) {
  // charts are always laid out left-to-right; labels (Arabic included) still render correctly
  return <div dir="ltr" style={{ height }}><ResponsiveContainer width="100%" height="100%">{children}</ResponsiveContainer></div>;
}

export default function AnalyticsPage() {
  const { t, lang } = useLanguage();
  const { role, mode } = useUser();
  const isMember = role === "member";
  const [day, setDay] = useState("");
  const dayRef = useRef("");
  const { data, loading, error, reload } = useLoad(async () => {
    const repo = getRepo();
    const beds = await repo.listBeds();
    return { beds, syncedAt: new Date().toISOString() };
  });

  // تحديث لحظي: إعادة قراءة دورية بينما التاب مفتوح + استجابة فورية لتغيير البيانات من تاب تاني.
  useEffect(() => {
    // أول ما الساعة توصل 12 بتوقيت مصر يتغير «يوم التحليلات» فيتصفّر عداد اليوم تلقائياً.
    const checkDay = () => {
      const key = egyptDay(new Date());
      if (key !== dayRef.current) { dayRef.current = key; setDay(key); reload(); }
    };
    checkDay();
    const dayId = window.setInterval(checkDay, 5_000);
    const id = window.setInterval(() => { if (!document.hidden) reload(); }, 5_000);
    const onVisible = () => { if (!document.hidden) reload(); };
    const onStorage = () => { reload(); };
    document.addEventListener("visibilitychange", onVisible);
    window.addEventListener("focus", onVisible);
    window.addEventListener("storage", onStorage);
    return () => {
      window.clearInterval(dayId);
      window.clearInterval(id);
      document.removeEventListener("visibilitychange", onVisible);
      window.removeEventListener("focus", onVisible);
      window.removeEventListener("storage", onStorage);
    };
  }, [reload]);

  // أي تغيير في جدول الأسرّة (مريض / مهام / إسناد / حذف) يعمل تحديث فوري في الوضع الفعلي.
  useEffect(() => {
    if (mode !== "live") return;
    const sb = createClient();
    const channel = sb
      .channel("analytics-beds")
      .on("postgres_changes", { event: "*", schema: "public", table: "bed_followups" }, () => reload())
      .subscribe();
    return () => { void sb.removeChannel(channel); };
  }, [mode, reload]);

  const charts = useMemo(() => {
    if (!data) return null;
    const beds = data.beds ?? [];

    // متابعة الأسرّة: مسجّل (له اسم مريض) / بالانتظار + توزيع على فريق العمل
    const bedsRegistered = beds.filter((b) => !!b.patient_name?.trim()).length;
    const bedsDoctors = beds.filter((b) => isGroupComplete(b, "doctor")).length;
    const bedsNurses = beds.filter((b) => isGroupComplete(b, "nurse")).length;
    const bedsNeedFollowup = beds.filter((b) => !isGroupComplete(b, "doctor") || !isGroupComplete(b, "nurse")).length;
    const bedStatus = [
      { name: t("dash_beds_registered"), value: bedsRegistered, fill: COLORS.success },
      { name: t("comparison_awaiting_engineer"), value: beds.length - bedsRegistered, fill: COLORS.warning },
    ].filter((d) => d.value > 0);

    // يوم التحليلات يبدأ 12:00 بتوقيت مصر؛ عداد اليوم يتصفّر مع أول لحظة في اليوم الجديد.
    const start = new Date(`${day || "1970-01-01"}T12:00:00Z`);
    start.setUTCDate(start.getUTCDate() - 6);
    const since = start.toISOString().slice(0, 10);
    const byOwner = new Map<string, { name: string; registered: number; pending: number; today: number; days: Set<string> }>();
    let todayCount = 0;
    for (const b of beds) {
      const name = b.owner_name?.trim() || t("no_assignee");
      const row = byOwner.get(name) ?? { name, registered: 0, pending: 0, today: 0, days: new Set<string>() };
      if (b.patient_name?.trim()) {
        row.registered++;
        const bedDay = egyptDay(b.updated_at || b.dr_edit_date || b.nurse_edit_date || "");
        if (bedDay >= since && bedDay) row.days.add(bedDay);
        if (day && bedDay === day) { row.today++; todayCount++; }
      } else row.pending++;
      byOwner.set(name, row);
    }
    const perfRows = [...byOwner.values()].map((r) => ({ name: r.name, days: r.days.size, registered: r.registered, today: r.today }));
    const bedRows = perfRows.slice().sort((a, b) => b.registered - a.registered);

    // منتظم = سجّل في 5 أيام أو أكثر من آخر 7؛ الباقي محتاج انتباه.
    const top = perfRows.filter((r) => r.days >= 5).sort((a, b) => b.days - a.days || b.registered - a.registered);
    const bottom = perfRows.filter((r) => r.days < 5).sort((a, b) => a.days - b.days || a.registered - b.registered);
    return { bedStatus, bedRows, bedsRegistered, bedsTotal: beds.length, bedsDoctors, bedsNurses, bedsNeedFollowup, todayCount, top, bottom };
  }, [data, day, t]);

  if (loading && !data) return <Loading />;
  if (error || !charts) return <p className="p-4 text-destructive">{t("error")}</p>;

  return (
    <div className="space-y-4">
      <PageHeader
        title={t("analytics")}
        actions={
          <>
            <span className="flex items-center gap-2 text-xs text-muted-foreground"><span className="h-2 w-2 animate-pulse rounded-full bg-success" />{t("dash_live")}</span>
            <span className="text-xs text-muted-foreground">{t("dash_last_sync")}: {formatDateTime(data?.syncedAt, lang)}</span>
            <Button size="sm" variant="outline" onClick={() => reload()}><RefreshCw className="h-3.5 w-3.5" />{t("dash_sync_now")}</Button>
          </>
        }
      />

      {!isMember && <Card id="bed-registration">
        <CardHeader className="flex-row items-center justify-between space-y-0">
          <CardTitle>{t("dash_bed_registration")}</CardTitle>
          <p dir="ltr" className="rounded-md bg-muted px-2 py-1 text-sm font-semibold tabular-nums">{charts.bedsRegistered} / {charts.bedsTotal}</p>
        </CardHeader>
        <CardContent>
          {charts.bedsTotal === 0 ? <EmptyState /> : (
            <div className="space-y-4">
              <div className="relative mx-auto max-w-md">
                <Chart height={300}>
                  <PieChart>
                    <Pie data={charts.bedStatus} dataKey="value" nameKey="name" innerRadius={75} outerRadius={115} paddingAngle={2}>
                      {charts.bedStatus.map((d) => <Cell key={d.name} fill={d.fill} />)}
                    </Pie>
                    <Tooltip />
                    <Legend />
                  </PieChart>
                </Chart>
                <div className="pointer-events-none absolute inset-0 flex flex-col items-center justify-center pb-8">
                  <span dir="ltr" className="text-2xl font-bold tabular-nums">{charts.bedsRegistered} / {charts.bedsTotal}</span>
                  <span className="text-xs text-muted-foreground">{t("dash_beds_registered")}</span>
                </div>
              </div>

              <div className="space-y-2 border-t pt-4">
                <p className="text-sm font-medium">{t("dash_beds_by_engineer")}</p>
                {charts.bedRows.length === 0 ? <EmptyState /> : (
                  <Chart height={Math.max(400, charts.bedRows.length * 80)}>
                    <BarChart data={charts.bedRows} layout="vertical" margin={{ left: 8, right: 24 }}>
                      <CartesianGrid strokeDasharray="3 3" horizontal={false} />
                      <XAxis type="number" allowDecimals={false} />
                      <YAxis type="category" dataKey="name" width={130} tick={{ fontSize: 12 }} />
                      <Tooltip />
                      <Legend />
                      <Bar dataKey="registered" stackId="b" name={t("dash_beds_registered")} fill={COLORS.success} radius={[0, 0, 0, 0]} />
                      <Bar dataKey="pending" stackId="b" name={t("comparison_awaiting_engineer")} fill={COLORS.warning} radius={[0, 4, 4, 0]} />
                    </BarChart>
                  </Chart>
                )}
              </div>

              <div className="grid grid-cols-2 gap-3 border-t pt-4 sm:grid-cols-5">
                <StatCard label={t("dash_today_registrations")} value={charts.todayCount} tone="info" />
                <StatCard label={t("beds_stat_total")} value={charts.bedsTotal} />
                <StatCard label={t("beds_stat_doctors")} value={charts.bedsDoctors} tone="success" />
                <StatCard label={t("beds_stat_nurses")} value={charts.bedsNurses} tone="success" />
                <StatCard label={t("beds_open")} value={charts.bedsNeedFollowup} tone="warning" />
              </div>
              <p className="text-xs text-muted-foreground">{t("dash_daily_reset_hint")}</p>
            </div>
          )}
        </CardContent>
      </Card>}

      <div className="grid gap-4 md:grid-cols-2">
        <Card>
          <CardHeader><CardTitle>{t("top_cooperative")}</CardTitle></CardHeader>
          <CardContent>
            {charts.top.length === 0 ? <EmptyState /> : (
              <ol className="divide-y text-sm">
                {charts.top.map((r) => (
                  <li key={r.name} className="flex items-center justify-between py-2">
                    <span className="font-medium">{r.name}</span>
                    <span className="text-xs text-muted-foreground">{r.days} {t("dash_days")}</span>
                  </li>
                ))}
              </ol>
            )}
          </CardContent>
        </Card>

        <Card>
          <CardHeader><CardTitle>{t("needs_attention")}</CardTitle></CardHeader>
          <CardContent>
            {charts.bottom.length === 0 ? <EmptyState /> : (
              <ol className="divide-y text-sm">
                {charts.bottom.map((r) => (
                  <li key={r.name} className="flex items-center justify-between py-2">
                    <span className="font-medium">{r.name}</span>
                    <span className="text-xs text-muted-foreground">{r.days} {t("dash_days")}</span>
                  </li>
                ))}
              </ol>
            )}
          </CardContent>
        </Card>
      </div>
    </div>
  );
}
