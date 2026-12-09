#!/usr/bin/env python3
"""ContentBuilder: يحول المحتوى ويفصل الإجابات.

المدخل:  Content/source/  (subjects.json + pdfs/ + images/ + questions/ فيها answer وexplanation)
المخرج:
  StudyLock/Resources/Content/      ← يدخل حزمة التطبيق، الأسئلة بدون إجابات
  Build/StudyLock-Answers.pack      ← الإجابات بس، ينسخها سكربت التثبيت لمجلد الحارس (root، 600)
  Build/content-report.md           ← عدد أسئلة كل درس، والمشاكل، وعينة ٢٠ سؤال عشوائي تراجعها بنفسك

الاستخدام:  python3 Tools/ContentBuilder.py
"""
import json, os, random, shutil, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "Content", "source")
OUT = os.path.join(ROOT, "StudyLock", "Resources", "Content")
BUILD = os.path.join(ROOT, "Build")
DEV_ANSWERS = os.path.expanduser("~/Library/Application Support/StudyLock-Dev/StudyLock-Answers.pack")


def main():
    cat = json.load(open(os.path.join(SRC, "subjects.json"), encoding="utf-8"))
    settings = cat.get("settings", {})
    min_q = settings.get("minQuestionsPerLesson", 10)
    if os.path.isdir(OUT):
        shutil.rmtree(OUT)
    os.makedirs(OUT)
    os.makedirs(BUILD, exist_ok=True)
    answers, problems, table, pool = {}, [], [], []
    seen_text = {}

    for s in cat["subjects"]:
        files = {f["id"]: f for f in s.get("files", [])}
        for f in files.values():
            src = os.path.join(SRC, f["pdf"])
            if not os.path.exists(src):
                problems.append(f"ملف ناقص: {f['pdf']}")
                continue
            dst = os.path.join(OUT, f["pdf"])
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(src, dst)
        for u in s["units"]:
            for l in u["lessons"]:
                key = f"{s['id']}/{l['id']}"
                for r in l.get("ranges", []):
                    if r["file"] not in files:
                        problems.append(f"{key}: النطاق يشير لملف غير معروف {r['file']}")
                if not s.get("hasTests", True):
                    table.append((key, l["title"], "بدون اختبار"))
                    continue
                qpath = l.get("questions")
                if not qpath or not os.path.exists(os.path.join(SRC, qpath)):
                    problems.append(f"{key}: ملف الأسئلة ناقص")
                    table.append((key, l["title"], 0))
                    continue
                qs = json.load(open(os.path.join(SRC, qpath), encoding="utf-8"))
                stripped, lesson_answers = [], {}
                for q in qs:
                    qid = q.get("id")
                    if qid in lesson_answers:
                        problems.append(f"{key}: معرّف مكرر {qid}")
                    if "answer" not in q:
                        problems.append(f"{key}/{qid}: بدون جواب")
                        continue
                    if q["type"] == "mcq":
                        ids = [c["id"] for c in q.get("choices", [])]
                        if not 2 <= len(ids) <= 5:
                            problems.append(f"{key}/{qid}: عدد الخيارات {len(ids)}")
                        if q["answer"] not in ids:
                            problems.append(f"{key}/{qid}: الجواب مو من الخيارات")
                    elif q["type"] == "truefalse":
                        if not isinstance(q["answer"], bool):
                            problems.append(f"{key}/{qid}: جواب صح وخطأ لازم true أو false")
                    else:
                        problems.append(f"{key}/{qid}: نوع غير مدعوم {q['type']}")
                        continue
                    t = q["text"].strip()
                    if t in seen_text:
                        problems.append(f"{key}/{qid}: نفس نص {seen_text[t]}")
                    seen_text[t] = f"{key}/{qid}"
                    lesson_answers[qid] = {"answer": q["answer"], "explanation": q.get("explanation", "")}
                    pool.append((key, q))
                    clean = {k: v for k, v in q.items() if k not in ("answer", "explanation")}
                    stripped.append(clean)
                    if q.get("image"):
                        copy_asset(q["image"], problems)
                    for c in q.get("choices", []):
                        if c.get("image"):
                            copy_asset(c["image"], problems)
                if len(stripped) < min_q:
                    problems.append(f"{key}: {len(stripped)} أسئلة بس (الحد الأدنى {min_q})")
                dst = os.path.join(OUT, qpath)
                os.makedirs(os.path.dirname(dst), exist_ok=True)
                json.dump(stripped, open(dst, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
                answers[key] = lesson_answers
                table.append((key, l["title"], len(stripped)))

    json.dump(cat, open(os.path.join(OUT, "subjects.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    pack = os.path.join(BUILD, "StudyLock-Answers.pack")
    json.dump(answers, open(pack, "w", encoding="utf-8"), ensure_ascii=False)
    os.chmod(pack, 0o600)

    random.seed(42)
    sample = random.sample(pool, min(20, len(pool)))
    with open(os.path.join(BUILD, "content-report.md"), "w", encoding="utf-8") as r:
        r.write("# تقرير المحتوى\n\n| الدرس | العنوان | الأسئلة |\n| --- | --- | --- |\n")
        for k, t, n in table:
            r.write(f"| {k} | {t} | {n} |\n")
        r.write("\n## المشاكل\n\n" + ("\n".join(f"- {p}" for p in problems) if problems else "ما فيه مشاكل.") + "\n")
        r.write("\n## عينة ٢٠ سؤال: تأكد من إجاباتها بنفسك\n\n")
        for i, (k, q) in enumerate(sample, 1):
            ans = q["answer"]
            if q["type"] == "mcq":
                ans = next((c["text"] for c in q["choices"] if c["id"] == ans), ans)
            else:
                ans = "صح" if ans else "خطأ"
            r.write(f"{i}. ({k}) {q['text']}\n   - الإجابة: **{ans}**\n")

    if "--dev" in sys.argv:
        os.makedirs(os.path.dirname(DEV_ANSWERS), exist_ok=True)
        shutil.copy2(pack, DEV_ANSWERS)
        print("نسخت الإجابات لمجلد نسخة التطوير:", DEV_ANSWERS)

    print(f"المواد: {len(cat['subjects'])}، الدروس: {len(table)}، الأسئلة: {len(pool)}، المشاكل: {len(problems)}")
    for p in problems:
        print(" -", p)
    print("التقرير:", os.path.join(BUILD, "content-report.md"))


def copy_asset(rel, problems):
    src = os.path.join(SRC, rel)
    if not os.path.exists(src):
        problems.append(f"صورة ناقصة: {rel}")
        return
    dst = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    shutil.copy2(src, dst)


if __name__ == "__main__":
    main()
