# علباب (Al-Bab)

تطبيق توصيل طلبات للمطاعم والمحلات في العراق.

| المجلد | ما هو |
|---|---|
| `apps/merchant` | تطبيق النشاط التجاري (مطعم، بوتيك، قرطاسية...) — أندرويد وآيفون |
| `apps/courier` | تطبيق المندوب — أندرويد وآيفون |
| `apps/admin` | لوحة الإدارة — موقع ويب |
| `packages/al_bab_core` | كود مشترك: النماذج، تسجيل الدخول، الخرائط، الاتصال بالخادم |
| `functions` | منطق الخادم (Firebase Cloud Functions) |
| `firestore.rules`, `storage.rules` | صلاحيات قاعدة البيانات والصور |

## كيف يعمل

1. صاحب المحل يسجّل (الاسم، النوع، الهاتف، الموقع) وينتظر موافقة الإدارة.
2. المندوب يسجّل (الاسم، البطاقة الوطنية بوجهيها، بطاقة السكن، صورة شخصية، التعهد مع التوقيع) وينتظر الموافقة.
3. صاحب المحل يطلب مندوباً: يختار منطقة الزبون، يكتب رقم الزبون وسعر الطلب، ويرفق صورة الوصل إن أراد. أجرة التوصيل ثابتة لكل منطقة حسب بُعدها عن المحل.
4. يصل العرض للمناديب المتصلين القريبين (3 كم، ثم 5، ثم 8، ثم 12) مع عداد 10 ثوانٍ. أول من يقبل يأخذ الطلب ويختفي العرض من الباقين.
5. المندوب يستلم الطلب ويدفع سعره نقداً للمحل، ثم يوصله ويستلم من الزبون سعر الطلب + أجرة التوصيل.
6. عند التوصيل تُخصم 250 دينار من محفظة المندوب. إذا رفض الزبون لا يُخصم شيء، ويعيد المندوب الطلب للمحل، وصاحب المحل يرجع له المبلغ ويؤكد الاستلام.
7. عندما لا يكفي الرصيد لطلب واحد يتوقف التطبيق عند المندوب حتى يشحن (أقل شحن 10,000 دينار). في النسخة الأولى يدفع المندوب للإدارة (نقداً أو زين كاش أو كي كارد) والإدارة تضيف الرصيد من اللوحة.
8. أقل عمل يومي 6 ساعات اتصال. كل يوم أقل من ذلك = إنذار. الإنذارات تُحسب أسبوعياً (من السبت). عند الإنذار الرابع في الأسبوع وما بعده تُخصم غرامة 1,000 دينار من المحفظة.

كل هذه الأرقام قابلة للتعديل من صفحة الإعدادات في لوحة الإدارة.

## التشغيل لأول مرة

يحتاج: Flutter 3.50 أو أحدث، Node.js 22، وحساب Firebase.

1. أنشئ مشروعاً في [Firebase Console](https://console.firebase.google.com) وفعّل خطة **Blaze** (الدوال تحتاجها).
2. فعّل: Authentication ← Phone، و Firestore، و Storage، و Cloud Messaging.
3. ثبّت الأدوات:
   ```bash
   npm install -g firebase-tools
   dart pub global activate flutterfire_cli
   firebase login
   ```
4. اربط كل تطبيق بالمشروع (هذا يستبدل ملف `lib/firebase_options.dart`):
   ```bash
   cd apps/merchant && flutterfire configure --project=PROJECT_ID
   cd ../courier   && flutterfire configure --project=PROJECT_ID
   cd ../admin     && flutterfire configure --project=PROJECT_ID
   ```
5. أنشئ مفتاح Google Maps من Google Cloud Console (Maps SDK for Android و iOS و JavaScript) وضعه مكان `GOOGLE_MAPS_API_KEY` في:
   `apps/merchant/android/app/src/main/AndroidManifest.xml`،
   `apps/courier/android/app/src/main/AndroidManifest.xml`،
   `apps/admin/web/index.html`.
6. انشر الخادم والصلاحيات:
   ```bash
   cd functions && npm install && cd ..
   firebase use PROJECT_ID
   firebase deploy --only functions,firestore,storage
   ```
7. سجّل دخولك مرة واحدة في لوحة الإدارة برقمك، ثم اجعل رقمك مديراً
   (ملف مفتاح الخدمة من Project settings ← Service accounts):
   ```bash
   GOOGLE_APPLICATION_CREDENTIALS=service-account.json node scripts/make-admin.js +9647XXXXXXXXX
   ```
8. من لوحة الإدارة أضف **مناطق التوصيل** وراجع **الإعدادات**.
9. انشر لوحة الإدارة:
   ```bash
   cd apps/admin && flutter build web && cd ../.. && firebase deploy --only hosting
   ```

## الاختبارات

```bash
cd functions && npm test                 # قواعد العمل (المحفظة، الأجرة، الإنذارات...)
cd functions && npm run e2e              # المسار كاملاً على محاكي Firebase (يحتاج firebase-tools و Java)
cd packages/al_bab_core && flutter test  # أرقام الهواتف والأجرة
```

## ملاحظات

- المنطقة الزمنية: بغداد (UTC+3). منطقة الخادم `europe-west1` (غيّرها في `functions/src/region.ts` و `packages/al_bab_core/lib/src/api.dart` قبل أول نشر إن أردت).
- يحسب التطبيق ساعات العمل فقط وتطبيق المندوب مفتوح ومتصل. إذا أُغلق التطبيق تتوقف الساعات.
- نص التعهد موجود في `functions/src/accounts.ts` و `apps/courier/lib/screens/register_screen.dart`. يُنصح بمراجعته مع محامٍ.
