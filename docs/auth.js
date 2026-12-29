// Bejelentkezés (Firebase Authentication) és mentés (Cloud Firestore: gym/{uid} + gym/{uid}/sessions).
// Az oldal fő szkriptje adja: window.Gym.attach(api, uid), Gym.detach(), Gym.setWho(név, üzenet).
import { firebaseConfig } from './firebase-config.js';

const $ = (id) => document.getElementById(id);
const Gym = window.Gym;

const MSG = {
  'auth/invalid-credential': 'Hibás e-mail-cím vagy jelszó.',
  'auth/wrong-password': 'Hibás jelszó.',
  'auth/user-not-found': 'Nincs ilyen felhasználó.',
  'auth/email-already-in-use': 'Ezzel az e-mail-címmel már van fiók, lépj be.',
  'auth/weak-password': 'A jelszó legalább 6 karakter legyen.',
  'auth/invalid-email': 'Érvénytelen e-mail-cím.',
  'auth/popup-closed-by-user': 'A bejelentkező ablak bezárult.',
  'auth/popup-blocked': 'A böngésző letiltotta a felugró ablakot.',
  'auth/network-request-failed': 'Nincs internetkapcsolat.',
  'auth/too-many-requests': 'Túl sok próbálkozás, próbáld újra később.'
};
MSG['standalone-google'] = 'A kezdőképernyős appban a Google-belépés nem mindig működik. Megoldás: írd be lent a Gmail-címed, nyomd meg az „Elfelejtett jelszó” gombot, a levélben állíts be egy jelszót, és utána lépj be e-maillel és jelszóval. Ugyanaz a fiók marad, minden adatoddal.';
const msgOf = (e) => MSG[e && e.code] || ('A bejelentkezés nem sikerült: ' + ((e && e.message) || ''));

start().catch((e) => { console.error(e); Gym.setWho(null, 'A bejelentkezés most nem érhető el.'); });

async function start() {
  const V = '10.12.2';
  const [{ initializeApp }, A, F] = await Promise.all([
    import(`https://www.gstatic.com/firebasejs/${V}/firebase-app.js`),
    import(`https://www.gstatic.com/firebasejs/${V}/firebase-auth.js`),
    import(`https://www.gstatic.com/firebasejs/${V}/firebase-firestore.js`)
  ]);
  const app = initializeApp(firebaseConfig);
  // tartós bejelentkezés (IndexedDB, tartalékként localStorage)
  const auth = A.initializeAuth(app, { persistence: [A.indexedDBLocalPersistence, A.browserLocalPersistence], popupRedirectResolver: A.browserPopupRedirectResolver });
  // ha átirányításos belépésből jöttünk vissza, a hibát kiírjuk
  A.getRedirectResult(auth).catch((e) => setTimeout(() => err(msgOf(e)), 500));
  auth.languageCode = 'hu';
  let db;
  try { db = F.initializeFirestore(app, { localCache: F.persistentLocalCache({ tabManager: F.persistentMultipleTabManager() }) }); }
  catch (e) { db = F.getFirestore(app); }

  const err = (t) => { const el = $('login-err'); if (el) el.textContent = t || ''; };
  const email = () => ($('login-email') || {}).value.trim();
  const pass = () => ($('login-pass') || {}).value;
  const run = async (fn) => { err(''); try { await fn(); } catch (e) { err(msgOf(e)); } };

  // A beállítások fül újrarajzolódik, ezért eseménydelegálással figyelünk.
  document.addEventListener('click', (e) => {
    const id = e.target && e.target.id;
    if (id === 'login-google') {
      if (auth.currentUser) return; // már be vagyunk lépve
      const prov = new A.GoogleAuthProvider(); prov.setCustomParameters({ prompt: 'select_account' });
      // kezdőképernyőre tett appban (iPhone) a felugró ablak nem tud visszaszólni: ott átirányítás kell
      const standalone = window.navigator.standalone || matchMedia('(display-mode: standalone)').matches;
      run(async () => {
        // kezdőképernyős appban (iPhone) is a felugró ablak a megbízhatóbb; ha az nem megy, átirányítás
        try { await A.signInWithPopup(auth, prov); }
        catch (x) {
          if (x && (x.code === 'auth/popup-blocked' || x.code === 'auth/operation-not-supported-in-this-environment')) return A.signInWithRedirect(auth, prov);
          if (standalone && x && x.code !== 'auth/invalid-credential') throw Object.assign(new Error(), { code: 'standalone-google' });
          throw x;
        }
      });
    }
    else if (id === 'login-register') {
      const f = $('login-form'); if (!f.reportValidity()) return;
      run(() => A.createUserWithEmailAndPassword(auth, email(), pass()));
    } else if (id === 'login-reset') {
      if (!email()) { err('Írd be az e-mail-címed, és oda küldjük a jelszó-visszaállító levelet.'); return; }
      A.sendPasswordResetEmail(auth, email()).then(() => err('Elküldtük a levelet.')).catch((x) => err(msgOf(x)));
    } else if (id === 'logout') {
      if (confirm((window.hasLiveWorkout && window.hasLiveWorkout() ? '⚠ Folyamatban lévő edzésed van, kilépéskor az elvész! ' : '') + 'Kilépsz? Az adataid a felhőben megmaradnak.')) A.signOut(auth);
    }
  });
  document.addEventListener('submit', (e) => {
    if (e.target.id !== 'login-form') return;
    e.preventDefault();
    run(() => A.signInWithEmailAndPassword(auth, email(), pass()));
  });

  let attached = null;
  A.onAuthStateChanged(auth, async (u) => {
    if (u) {
      if (attached === u.uid) return;
      attached = u.uid;
      // egy fiók terve és naplója; a sajátnál ez bővül az órával, a listázással és a gyerekprofilokkal
      const store = (uid) => { const ref = F.doc(db, 'gym', uid), col = F.collection(db, 'gym', uid, 'sessions'); return {
        uid,
        getDoc: async () => { const s = await F.getDoc(ref); return s.exists() ? s.data() : null; },
        // olvasás + összefésülés + írás egy tranzakcióban: két készülék nem írhatja felül egymást (fn: null = nincs mit írni)
        syncDoc: (fn) => F.runTransaction(db, async (t) => { const s = await t.get(ref); const o = fn(s.exists() ? s.data() : null); if (o) t.set(ref, o); }),
        listSessions: async () => (await F.getDocs(col)).docs.map((d) => d.data()),
        addSession: (s) => F.setDoc(F.doc(col, s.id), s),
        delSession: (id) => F.deleteDoc(F.doc(col, id)),
        // írási jog próbája: semmit nem változtat (üres összefésülés + nem létező bejegyzés törlése)
        canWrite: () => Promise.race([
          (async () => { await F.runTransaction(db, async (t) => { const s = await t.get(ref); if (s.exists()) t.set(ref, {}, { merge: true }); }); await F.deleteDoc(F.doc(col, '_proba')); })(),
          new Promise((_, no) => setTimeout(() => no(new Error('időtúllépés')), 12000))
        ])
      }; };
      const api = Object.assign(store(u.uid), {
        forUser: (uid) => Object.assign(store(uid), { kid: true }), // szülő mód
        // Garmin óra: a terv tömör másolata, párosító kód, beérkező edzések
        watchPut: (k, days) => F.setDoc(F.doc(db, 'gymWatch', k), { uid: u.uid, days, at: Date.now() }),
        watchPairPut: (code, k, exp) => F.setDoc(F.doc(db, 'gymPair', code), { uid: u.uid, key: k, exp: F.Timestamp.fromMillis(exp) }),
        watchListen: (k, cb) => F.onSnapshot(F.collection(db, 'gymWatch', k, 'in'), (q) => cb(q.docs.map((d) => ({ id: d.id, s: d.data().s }))), (e) => console.warn('Óra figyelése', e)),
        watchDone: (k, id) => F.deleteDoc(F.doc(db, 'gymWatch', k, 'in', id)),
        watchDrop: async (k) => {
          for (const d of (await F.getDocs(F.collection(db, 'gymWatch', k, 'in'))).docs) await F.deleteDoc(d.ref);
          await F.deleteDoc(F.doc(db, 'gymWatch', k));
        },
        me: { name: u.displayName || '', email: u.email || '' },
        // admin (csak ha a szabályok engedik): mindenki listája, más naplója és terve
        adminList: async () => {
          const docs = (await F.getDocs(F.collection(db, 'gym'))).docs.filter((d) => d.id !== u.uid);
          return Promise.all(docs.map(async (d) => {
            const x = d.data();
            // a napló számát és utolsó dátumát magából a naplóból számoljuk
            const ss = (await F.getDocs(F.collection(db, 'gym', d.id, 'sessions'))).docs.map((z) => z.data());
            return { uid: d.id, name: x.name || '', email: x.email || '', count: ss.length, last: ss.reduce((m, z) => Math.max(m, z.date || 0), 0), at: x.at || 0 };
          }));
        },
        adminSessions: async (uid) => (await F.getDocs(F.collection(db, 'gym', uid, 'sessions'))).docs.map((d) => d.data()),
        adminDoc: async (uid) => { const s = await F.getDoc(F.doc(db, 'gym', uid)); return s.exists() ? s.data() : null; }
      });
      Gym.setWho(u.displayName || u.email || 'ismeretlen');
      try { await Gym.login(api, u.uid); }
      catch (e) { console.error(e); Gym.setWho(u.displayName || u.email, 'A felhős adatok betöltése nem sikerült (' + ((e && (e.code || e.message)) || 'ismeretlen hiba') + ').'); }
    } else {
      if (attached) { attached = null; Gym.detach(); }
      Gym.setWho(null);
    }
  });
}
