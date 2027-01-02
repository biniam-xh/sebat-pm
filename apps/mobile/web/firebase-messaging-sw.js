// Shows SebatPM pushes while the web app is closed or in the background
// (T-031). Firebase Hosting serves the project's web config at
// /__/firebase/init.js, so none is kept in the repo. A tap opens the link
// the Cloud Functions put on each push (webpush.fcmOptions.link).
importScripts('https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.14.1/firebase-messaging-compat.js');
importScripts('/__/firebase/init.js');

firebase.messaging();
