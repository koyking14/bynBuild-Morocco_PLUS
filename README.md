# المغرب+ | Morocco+

المشروع يحتوي على تطبيق Flutter وخادم جديد على Cloudflare. خادم Cloudflare يتولى API-Football والكاش وقاعدة البيانات والمهام المجدولة. يظل Firebase Messaging مستخدماً لإشعارات Android فقط.

## ترتيب الإعداد الصحيح

1. ابدأ بدليل الإعداد العربي داخل `cloudflare_backend/README_AR.md`.
2. أنشئ قاعدة D1 على Cloudflare وانسخ Database ID إلى `cloudflare_backend/wrangler.jsonc`.
3. أضف أسرار Cloudflare المطلوبة، ثم أضف أسرار النشر إلى GitHub وشغّل Workflow `Deploy Morocco+ Cloudflare Backend`.
4. اختبر Worker حتى يعرض `ok: true` و`database: connected` و`apiFootballSecret: true`.
5. أضف `API_BASE_URL` في GitHub Actions Variables أو Secrets، مع الاحتفاظ بقيم Firebase Messaging الحالية.
6. شغّل Workflow `Build APK` لبناء APK متصل بعنوان Cloudflare.

## تنبيه مهم

- لا تضع `API_FOOTBALL_KEY` أو ملف Firebase Service Account أو `CLOUDFLARE_API_TOKEN` في ملفات المشروع أو المحادثات أو مستودع GitHub.
- المجلد `legacy_firebase_functions_backup` نسخة احتياطية من خادم Firebase القديم، وليس هو الخادم المستخدم بعد الانتقال.
- لا يحتاج الخادم الجديد إلى Firebase Cloud Functions أو Firestore أو خطة Firebase Blaze. Firebase Messaging يبقى منفصلاً للإشعارات.
- يلزم بناء APK مرة واحدة بعد إدخال عنوان Cloudflare لأن رابط API يُضمّن في التطبيق وقت البناء. تحديث كود Worker لاحقاً لا يتطلب إعادة بناء APK طالما بقي عنوانه ثابتاً.

## الاختبارات المحلية

```bash
cd cloudflare_backend
npm install
npm test
```
