// TestFlight signing that reuses one certificate.
//
// A certificate's private key lives only in the keychain that made it, and
// every Actions runner starts empty, so automatic signing asked Apple for a
// new certificate on every run until the team hit its limit. The team now has
// one Apple Distribution certificate, kept as the IOS_DIST_P12 and
// IOS_DIST_P12_PASSWORD secrets and shared by its apps. `setup` imports it into
// a temporary keychain, finds each bundle's App Store profile by name (or makes
// it once, with that certificate), installs the profiles and writes the export
// options. `cleanup` removes the keychain. Nothing new is created on Apple's
// side after the first run.
//
//   node .github/scripts/ci-signing.mjs profiles   (App Store Connect half only)
//   node .github/scripts/ci-signing.mjs setup      (writes EXPORT_OPTIONS)
//   node .github/scripts/ci-signing.mjs cleanup
//
// Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH, APPLE_TEAM_ID, IOS_DIST_P12
// (base64), IOS_DIST_P12_PASSWORD, PROFILES ("bundle=Profile name,..."),
// CAPABILITIES ("bundle=ASSOCIATED_DOMAINS+...", optional: what the bundle's
// entitlements claim; a missing one is turned on and the profile remade),
// EXPORT_OPTIONS (path of the export options plist to write).

import { execFileSync } from "node:child_process";
import { createPrivateKey, randomBytes, sign } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join } from "node:path";

const ASC = "https://api.appstoreconnect.apple.com";
const WWDR = "https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer";
const TEMP = process.env.RUNNER_TEMP || tmpdir();
const KEYCHAIN = join(TEMP, "ci-sign.keychain-db");
const PROFILES = (process.env.PROFILES || "")
  .split(",")
  .map((pair) => pair.split("=").map((s) => s.trim()))
  .filter(([bundle, name]) => bundle && name);
const CAPABILITIES = new Map(
  (process.env.CAPABILITIES || "")
    .split(",")
    .map((pair) => pair.split("=").map((s) => s.trim()))
    .filter(([bundle, caps]) => bundle && caps)
    .map(([bundle, caps]) => [bundle, caps.split("+").map((c) => c.trim()).filter(Boolean)])
);

function token() {
  const b64 = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const body = `${b64({ alg: "ES256", kid: process.env.ASC_KEY_ID, typ: "JWT" })}.${b64({
    iss: process.env.ASC_ISSUER_ID,
    iat: now,
    exp: now + 600,
    aud: "appstoreconnect-v1",
  })}`;
  const key = createPrivateKey(readFileSync(process.env.ASC_KEY_PATH, "utf8"));
  return `${body}.${sign("sha256", Buffer.from(body), { key, dsaEncoding: "ieee-p1363" }).toString("base64url")}`;
}

async function asc(method, path, body) {
  const response = await fetch(`${ASC}${path}`, {
    method,
    headers: { Authorization: `Bearer ${token()}`, Accept: "application/json", "Content-Type": "application/json" },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await response.text();
  if (!response.ok) throw new Error(`${method} ${path} -> ${response.status}: ${text.slice(0, 600)}`);
  return text ? JSON.parse(text) : null;
}

function sh(cmd, args, env) {
  return execFileSync(cmd, args, { stdio: ["ignore", "pipe", "pipe"], env: { ...process.env, ...env } });
}

function summary(line) {
  if (process.env.GITHUB_STEP_SUMMARY) writeFileSync(process.env.GITHUB_STEP_SUMMARY, `${line}\n`, { flag: "a" });
  console.log(line);
}

function writeP12() {
  const p12 = join(TEMP, "ci-sign.p12");
  writeFileSync(p12, Buffer.from(process.env.IOS_DIST_P12, "base64"), { mode: 0o600 });
  return p12;
}

/** The Apple certificate record whose content matches the one in the .p12. */
async function certificateId(p12) {
  // macOS ships LibreSSL; OpenSSL 3 reads the same file only with -legacy.
  const read = (extra) =>
    sh("openssl", ["pkcs12", ...extra, "-in", p12, "-clcerts", "-nokeys", "-passin", "env:P12_PASS"], {
      P12_PASS: process.env.IOS_DIST_P12_PASSWORD,
    });
  let pem;
  try {
    pem = read([]);
  } catch {
    pem = read(["-legacy"]);
  }
  const pemFile = join(TEMP, "ci-sign.pem");
  writeFileSync(pemFile, pem);
  const der = sh("openssl", ["x509", "-in", pemFile, "-outform", "DER"]).toString("base64");
  rmSync(pemFile);
  const { data } = await asc("GET", "/v1/certificates?filter[certificateType]=DISTRIBUTION&limit=200");
  const match = data.find((cert) => cert.attributes.certificateContent === der);
  if (!match) throw new Error("IOS_DIST_P12 holds no Apple Distribution certificate this team still has. It was revoked or expired: make a new one.");
  return match.id;
}

/** Turns on the capabilities the bundle's entitlements claim. True when one was missing: a profile made before it lacks it. */
async function ensureCapabilities(bundle) {
  const wanted = CAPABILITIES.get(bundle.attributes.identifier) ?? [];
  if (!wanted.length) return false;
  const { data } = await asc("GET", `/v1/bundleIds/${bundle.id}/bundleIdCapabilities?limit=200`);
  const have = new Set(data.map((c) => c.attributes.capabilityType));
  let added = false;
  for (const capabilityType of wanted.filter((c) => !have.has(c))) {
    await asc("POST", "/v1/bundleIdCapabilities", {
      data: {
        type: "bundleIdCapabilities",
        attributes: { capabilityType },
        relationships: { bundleId: { data: { type: "bundleIds", id: bundle.id } } },
      },
    });
    summary(`Turned on ${capabilityType} for ${bundle.attributes.identifier}.`);
    added = true;
  }
  return added;
}

/** The bundle's App Store profile with that certificate, made once and reused. */
async function profile(certId, bundleId, name) {
  const bundles = await asc("GET", `/v1/bundleIds?filter[identifier]=${bundleId}&limit=20`);
  const bundle = bundles.data.find((b) => b.attributes.identifier === bundleId);
  if (!bundle) throw new Error(`No bundle id ${bundleId} in App Store Connect`);
  const stale = await ensureCapabilities(bundle);
  const found = await asc(
    "GET",
    `/v1/profiles?filter[name]=${encodeURIComponent(name)}&include=certificates&limit=20`
  );
  for (const p of found.data.filter((p) => p.attributes.name === name)) {
    const certs = p.relationships?.certificates?.data?.map((c) => c.id) ?? [];
    if (!stale && p.attributes.profileState === "ACTIVE" && certs.includes(certId)) return p;
    // Expired, invalid, made for another certificate, or made before a capability was turned on: replace it.
    await asc("DELETE", `/v1/profiles/${p.id}`);
  }
  const made = await asc("POST", "/v1/profiles", {
    data: {
      type: "profiles",
      attributes: { name, profileType: "IOS_APP_STORE" },
      relationships: {
        bundleId: { data: { type: "bundleIds", id: bundle.id } },
        certificates: { data: [{ type: "certificates", id: certId }] },
      },
    },
  });
  summary(`Made the App Store profile "${name}" (first run, or the old one was replaced).`);
  return made.data;
}

async function profiles() {
  if (!PROFILES.length) throw new Error('Set PROFILES, for example "com.example.app=Example App Store CI".');
  const p12 = writeP12();
  try {
    const certId = await certificateId(p12);
    const out = [];
    for (const [bundleId, name] of PROFILES) out.push({ bundleId, name, profile: await profile(certId, bundleId, name) });
    return { p12, out };
  } catch (error) {
    rmSync(p12, { force: true });
    throw error;
  }
}

function exportOptions() {
  const entries = PROFILES.map(([bundle, name]) => `    <key>${bundle}</key><string>${name}</string>`).join("\n");
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Apple Distribution</string>
  <key>provisioningProfiles</key>
  <dict>
${entries}
  </dict>
  <key>teamID</key><string>${process.env.APPLE_TEAM_ID}</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
`;
}

async function setup() {
  const { p12, out } = await profiles();
  for (const folder of [
    join(homedir(), "Library/MobileDevice/Provisioning Profiles"),
    join(homedir(), "Library/Developer/Xcode/UserData/Provisioning Profiles"),
  ]) {
    mkdirSync(folder, { recursive: true });
    for (const { profile: p } of out) {
      writeFileSync(join(folder, `${p.attributes.uuid}.mobileprovision`), Buffer.from(p.attributes.profileContent, "base64"));
    }
  }

  const keychainPassword = randomBytes(18).toString("base64url");
  if (process.env.GITHUB_ACTIONS) console.log(`::add-mask::${keychainPassword}`);
  sh("security", ["create-keychain", "-p", keychainPassword, KEYCHAIN]);
  sh("security", ["set-keychain-settings", "-lut", "21600", KEYCHAIN]);
  sh("security", ["unlock-keychain", "-p", keychainPassword, KEYCHAIN]);
  const wwdr = join(TEMP, "AppleWWDRCAG3.cer");
  sh("curl", ["-fsSL", "-o", wwdr, WWDR]);
  sh("security", ["import", wwdr, "-k", KEYCHAIN, "-T", "/usr/bin/codesign"]);
  sh("security", ["import", p12, "-k", KEYCHAIN, "-P", process.env.IOS_DIST_P12_PASSWORD, "-T", "/usr/bin/codesign", "-T", "/usr/bin/security"]);
  sh("security", ["set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", keychainPassword, KEYCHAIN]);
  const existing = sh("security", ["list-keychains", "-d", "user"])
    .toString()
    .split("\n")
    .map((line) => line.trim().replace(/^"|"$/g, ""))
    .filter(Boolean);
  sh("security", ["list-keychains", "-d", "user", "-s", KEYCHAIN, ...existing]);
  rmSync(p12);

  const target = process.env.EXPORT_OPTIONS || join(TEMP, "ExportOptions.plist");
  mkdirSync(dirname(target), { recursive: true });
  writeFileSync(target, exportOptions());
  summary(`Signing with the team's Apple Distribution certificate and ${out.map((o) => `"${o.name}"`).join(", ")}.`);
}

function cleanup() {
  if (existsSync(KEYCHAIN)) {
    try {
      sh("security", ["delete-keychain", KEYCHAIN]);
    } catch {}
  }
}

const command = process.argv[2];
if (command === "setup") await setup();
else if (command === "cleanup") cleanup();
else if (command === "profiles") {
  const { p12, out } = await profiles();
  rmSync(p12);
  for (const { bundleId, name, profile: p } of out) console.log(`${bundleId}\t${name}\t${p.attributes.profileState}\t${p.attributes.uuid}`);
} else {
  console.error("usage: ci-signing.mjs profiles|setup|cleanup");
  process.exit(2);
}
