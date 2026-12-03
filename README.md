# المغرب+ | Morocco+
مفتاح API-Football (مطلوب): ضعه في config/api_key.txt (استخدم مستودعًا خاصًا) أو كسر باسم API_FOOTBALL_KEY.
إشعارات Firebase (اختيارية): config/firebase.env أو أسرار FB_API_KEY, FB_APP_ID, FB_SENDER_ID, FB_PROJECT_ID.
Backend: cd functions && npm i && firebase functions:secrets:set API_FOOTBALL_KEY && firebase deploy --only functions
