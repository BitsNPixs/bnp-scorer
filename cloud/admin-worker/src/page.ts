// The proof page (step 3's first part): shows that Cloudflare Access let
// the visitor in, and that Firebase's Google sign-in works on this address,
// on a phone and a computer. The admin console replaces it once both hold.
// The Firebase web config is public by design (it names the project; the
// rules and the server decide what anyone may do).
const firebaseConfig = {
  apiKey: "AIzaSyBrEnzfMpp5wCwnOzNwRo0Lm0oPCXjVC-c",
  authDomain: "bnp-scorer.firebaseapp.com",
  projectId: "bnp-scorer",
  appId: "1:482745302753:web:5355e24b83a0088bcc41a0",
};

export const page = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow">
<title>BNP Scorer admin</title>
<style>
  :root { color-scheme: dark; --night:#081008; --surface:#10160e; --line:#26311f; --chalk:#eaf1e6;
    --muted:#a3b29a; --neon:#7dc43a; --amber:#ffb21e; --red:#ff4d5e; }
  * { box-sizing: border-box; }
  body { margin:0; background:var(--night); color:var(--chalk); font:16px/1.5 system-ui, sans-serif; }
  main { width:min(560px, 100% - 28px); margin:0 auto; padding:24px 0 48px; }
  h1 { font-size:26px; margin:0 0 4px; }
  p.lead { color:var(--muted); margin:0 0 20px; }
  .step { background:var(--surface); border:1px solid var(--line); border-radius:16px; padding:14px 16px; margin-bottom:12px; }
  .step h2 { font-size:15px; margin:0 0 6px; }
  .ok { color:var(--neon); } .wait { color:var(--amber); } .bad { color:var(--red); }
  button { font:600 15px system-ui, sans-serif; border:0; border-radius:12px; padding:11px 16px;
    background:var(--neon); color:var(--night); margin-top:8px; }
  button.ghost { background:transparent; color:var(--chalk); border:1px solid var(--line); }
  code { font-size:13px; color:var(--muted); word-break:break-all; }
</style>
</head>
<body>
<main>
  <h1>BNP Scorer admin</h1>
  <p class="lead">Proof of the sign-in: two checks, nothing else on this page yet.</p>

  <section class="step">
    <h2>1. Cloudflare's door</h2>
    <div id="door" class="wait">Checking…</div>
  </section>

  <section class="step">
    <h2>2. Firebase sign-in on this address</h2>
    <div id="fb" class="wait">Loading…</div>
    <button id="signin" hidden>Sign in with Google</button>
    <button id="signout" class="ghost" hidden>Sign out</button>
  </section>
</main>
<script type="module">
  const door = document.getElementById("door");
  const fb = document.getElementById("fb");
  const signin = document.getElementById("signin");
  const signout = document.getElementById("signout");
  let doorEmail = null;

  try {
    const me = await (await fetch("/api/whoami", { cache: "no-store" })).json();
    doorEmail = me.email;
    door.className = "ok";
    door.textContent = "Let in as " + me.email;
  } catch (e) {
    door.className = "bad";
    door.textContent = "Could not ask the Worker: " + e;
  }

  try {
    const { initializeApp } = await import("https://www.gstatic.com/firebasejs/13.4.0/firebase-app.js");
    const auth = await import("https://www.gstatic.com/firebasejs/13.4.0/firebase-auth.js");
    const app = initializeApp(${JSON.stringify(firebaseConfig)});
    const a = auth.getAuth(app);
    await auth.setPersistence(a, auth.browserLocalPersistence);
    auth.onAuthStateChanged(a, async (user) => {
      if (!user) {
        fb.className = "wait";
        fb.textContent = "Not signed in to Firebase.";
        signin.hidden = false;
        signout.hidden = true;
        return;
      }
      const token = await user.getIdTokenResult();
      const same = doorEmail && user.email && user.email.toLowerCase() === doorEmail.toLowerCase();
      fb.className = same ? "ok" : "wait";
      fb.innerHTML = "";
      const line = (text) => { const d = document.createElement("div"); d.textContent = text; fb.appendChild(d); };
      line("Signed in to Firebase as " + user.email);
      line(same ? "Same account as the door." : "A different account from the door.");
      line("Admin flag: " + (token.claims.admin === true ? "yes" : "not set yet (expected for now)"));
      signin.hidden = true;
      signout.hidden = false;
    });
    signin.onclick = async () => {
      fb.className = "wait";
      fb.textContent = "Opening Google…";
      try {
        await auth.signInWithPopup(a, new auth.GoogleAuthProvider());
      } catch (e) {
        fb.className = "bad";
        fb.textContent = "Sign-in failed: " + (e && e.code ? e.code : e);
        signin.hidden = false;
      }
    };
    signout.onclick = () => auth.signOut(a);
  } catch (e) {
    fb.className = "bad";
    fb.textContent = "Firebase did not load: " + e;
  }
</script>
</body>
</html>
`;
