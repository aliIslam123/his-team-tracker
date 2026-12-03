"use client";
import { useState } from "react";
import { toast } from "sonner";
import { useLanguage } from "@/components/providers/language-provider";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { PageHeader } from "@/components/shared";

interface BedRow {
  hospital_id: string;
  bed_no: string;
  location: string;
  patient_name: string;
  notes: string;
  tasks: Record<string, unknown>;
}

const HOSPITAL_ID = "500b9728-d403-47a1-b01e-2faac795d711";
const SECRET = "his-import-2024";

export default function ImportHisBedsPage() {
  const { t } = useLanguage();
  const [jsonText, setJsonText] = useState("");
  const [preview, setPreview] = useState<BedRow[] | null>(null);
  const [parseError, setParseError] = useState<string | null>(null);
  const [importing, setImporting] = useState(false);
  const [result, setResult] = useState<{ imported: number } | null>(null);

  const handleParse = () => {
    setParseError(null);
    setResult(null);
    try {
      const raw = JSON.parse(jsonText.trim());
      const arr: BedRow[] = (Array.isArray(raw) ? raw : [raw]).map((r) => ({
        hospital_id: r.hospital_id ?? HOSPITAL_ID,
        bed_no: r.bed_no ?? r.bedNumber ?? "",
        location: r.location ?? r.roomNumber ?? "",
        patient_name: r.patient_name ?? r.currentPatient ?? "",
        notes: r.notes ?? "",
        tasks: r.tasks ?? {},
      }));
      if (!arr.length) throw new Error("لا توجد بيانات");
      setPreview(arr);
    } catch (e) {
      setParseError(String(e));
    }
  };

  const handleImport = async () => {
    if (!preview?.length) return;
    setImporting(true);
    setResult(null);
    try {
      const res = await fetch("/api/import-beds-from-his", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ secret: SECRET, beds: preview }),
      });
      const data = await res.json();
      if (!res.ok) throw new Error(data.error ?? "فشل الاستيراد");
      setResult({ imported: data.imported });
      toast.success(`✅ تم استيراد ${data.imported} سرير بنجاح`);
      setJsonText("");
      setPreview(null);
    } catch (err) {
      toast.error(String(err));
    } finally {
      setImporting(false);
    }
  };

  const consoleScript = `// 1) افتح holoolhis.docuin.com/icu/bedsoverview وأنت مسجّل دخول
// 2) افتح Console (F12) والصق هذا الكود:

(function(){
  const cards = document.querySelectorAll('.bed-card');
  if(!cards.length){alert('❌ مفيش سراير في الصفحة');return;}
  const beds=[];
  cards.forEach(c=>{
    const d=c.dataset;
    const m=(d.bedNumber||'').match(/\\d+$/);
    const bedNo=m?parseInt(m[0],10):(parseInt(d.bedSid||'1',10)||1);
    const vent=d.ventilator==='Yes'?' | Ventilator':'';
    const mon=d.monitor==='Yes'?' | Monitor':'';
    beds.push({
      hospital_id:"${HOSPITAL_ID}",
      bed_no:bedNo,
      location:d.roomNumber||'General',
      patient_name:d.currentPatient||'',
      notes:"Bed Code: "+(d.bedNumber||"")+" | Status:"+(d.status||"")+"|LOS:"+(d.los||"0")+"h|Type:"+(d.bedType||"")+vent+mon,
      tasks:{}
    });
  });
  copy(JSON.stringify(beds));
  alert('✅ تم نسخ بيانات '+beds.length+' سرير — الصقها في صفحة الاستيراد');
})();`;

  return (
    <div className="space-y-4">
      <PageHeader
        title="استيراد السراير من Holool HIS"
        description="انسخ بيانات السراير من holoolhis ثم الصقها هنا"
      />

      {/* Instructions */}
      <Card>
        <CardHeader>
          <CardTitle>الخطوة 1 — نسخ البيانات من Holool HIS</CardTitle>
        </CardHeader>
        <CardContent className="space-y-3">
          <ol className="list-decimal list-inside space-y-1 text-sm text-muted-foreground">
            <li>افتح <a href="https://holoolhis.docuin.com/icu/bedsoverview" target="_blank" rel="noreferrer" className="underline text-primary">holoolhis.docuin.com/icu/bedsoverview</a> وأنت مسجّل دخول</li>
            <li>اضغط <kbd className="border rounded px-1 text-xs">F12</kbd> ثم اذهب لتبويب <strong>Console</strong></li>
            <li>الصق الكود التالي واضغط <kbd className="border rounded px-1 text-xs">Enter</kbd></li>
          </ol>
          <div className="relative">
            <pre className="bg-muted rounded-md p-3 text-xs overflow-auto max-h-56 text-left" dir="ltr">
              {consoleScript}
            </pre>
            <Button
              size="sm"
              variant="outline"
              className="absolute top-2 end-2"
              onClick={() => {
                navigator.clipboard.writeText(consoleScript);
                toast.success("تم نسخ الكود ✅");
              }}
            >
              نسخ الكود
            </Button>
          </div>
          <p className="text-xs text-muted-foreground">
            سيظهر alert يقول &quot;تم النسخ&quot; — البيانات موجودة في الـ Clipboard تلقائياً.
          </p>
        </CardContent>
      </Card>

      {/* Paste JSON */}
      <Card>
        <CardHeader>
          <CardTitle>الخطوة 2 — الصق البيانات هنا</CardTitle>
        </CardHeader>
        <CardContent className="space-y-3">
          <textarea
            className="w-full h-40 rounded-md border bg-muted p-3 text-xs font-mono resize-y"
            dir="ltr"
            placeholder='[{"hospital_id":"...","bed_no":"hall1_ICU_A_001","location":"hall1_ICU1_A","patient_name":"...","notes":"...","tasks":{}}]'
            value={jsonText}
            onChange={(e) => { setJsonText(e.target.value); setPreview(null); setParseError(null); }}
          />
          {parseError && (
            <p className="text-sm text-destructive">❌ {parseError}</p>
          )}
          <Button onClick={handleParse} disabled={!jsonText.trim()}>
            معاينة البيانات
          </Button>
        </CardContent>
      </Card>

      {/* Preview */}
      {preview && (
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              معاينة السراير
              <Badge variant="secondary">{preview.length} سرير</Badge>
            </CardTitle>
          </CardHeader>
          <CardContent className="space-y-3">
            <div className="max-h-72 overflow-auto rounded-md border">
              <table className="min-w-[640px] text-sm">
                <thead className="sticky top-0 bg-card">
                  <tr className="border-b text-muted-foreground text-xs">
                    <th className="p-2 text-start">#</th>
                    <th className="p-2 text-start">رقم السرير</th>
                    <th className="p-2 text-start">القاعة</th>
                    <th className="p-2 text-start">المريض</th>
                    <th className="p-2 text-start">ملاحظات</th>
                  </tr>
                </thead>
                <tbody>
                  {preview.map((bed, i) => (
                    <tr key={i} className="border-b hover:bg-muted/40">
                      <td className="p-2 text-muted-foreground">{i + 1}</td>
                      <td className="p-2 font-mono text-xs">{bed.bed_no}</td>
                      <td className="p-2 text-xs">{bed.location}</td>
                      <td className="p-2">{bed.patient_name || <span className="text-muted-foreground italic">فارغ</span>}</td>
                      <td className="p-2 text-xs text-muted-foreground truncate max-w-[180px]">{bed.notes}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            {result && (
              <div className="rounded-md bg-green-50 dark:bg-green-950 border border-green-200 dark:border-green-800 p-3 text-sm text-green-800 dark:text-green-200">
                ✅ تم استيراد {result.imported} سرير بنجاح إلى قاعدة البيانات!
              </div>
            )}

            <div className="flex gap-2">
              <Button onClick={handleImport} disabled={importing}>
                {importing ? "جارٍ الاستيراد..." : `استيراد ${preview.length} سرير →`}
              </Button>
              <Button variant="outline" onClick={() => { setPreview(null); setJsonText(""); }}>
                إلغاء
              </Button>
            </div>
          </CardContent>
        </Card>
      )}
    </div>
  );
}
