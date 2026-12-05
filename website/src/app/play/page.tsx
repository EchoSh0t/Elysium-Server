import type { Metadata } from "next";
import Link from "next/link";
import { PageHeader } from "@/components/PageHeader";
import { SITE } from "@/lib/site";

export const metadata: Metadata = { title: "Play" };

const DOWNLOADS = [
  {
    platform: "Jar",
    detail: "Runs anywhere with Java 11 or newer — the same launcher and client as the installers",
    action: "Download the Jar",
    url: process.env.NEXT_PUBLIC_DOWNLOAD_JAR_URL || "https://elysiumrs.com/downloads/Elysium.jar",
    primary: true,
  },
  {
    platform: "Windows (64-bit)",
    detail: "Installer — Java included, so nothing to set up first",
    action: "Download the 64-bit installer",
    url: process.env.NEXT_PUBLIC_DOWNLOAD_WINDOWS_URL || "https://elysiumrs.com/downloads/ElysiumSetup.exe",
  },
  {
    platform: "macOS (Apple Silicon)",
    detail: ".dmg — signed and notarized by Apple",
    action: "Download the Apple Silicon .dmg",
    url: process.env.NEXT_PUBLIC_DOWNLOAD_MACOS_URL || "https://elysiumrs.com/downloads/Elysium-aarch64.dmg",
  },
  {
    platform: "macOS (Intel)",
    detail: ".dmg — signed and notarized by Apple",
    action: "Download the Intel .dmg",
    url: process.env.NEXT_PUBLIC_DOWNLOAD_MACOS_INTEL_URL || "https://elysiumrs.com/downloads/Elysium-x64.dmg",
  },
  {
    platform: "Linux (64-bit)",
    detail: "AppImage — Java included, runs anywhere",
    action: "Download the AppImage",
    url: process.env.NEXT_PUBLIC_DOWNLOAD_LINUX_URL || "https://elysiumrs.com/downloads/Elysium.AppImage",
  },
];

const OTHER_BUILDS = [
  {
    platform: "Windows (32-bit)",
    file: "ElysiumSetup32.exe",
    url: process.env.NEXT_PUBLIC_DOWNLOAD_WINDOWS_32_URL || "https://elysiumrs.com/downloads/ElysiumSetup32.exe",
  },
  {
    platform: "Windows (ARM)",
    file: "ElysiumSetupAArch64.exe",
    url: process.env.NEXT_PUBLIC_DOWNLOAD_WINDOWS_ARM_URL || "https://elysiumrs.com/downloads/ElysiumSetupAArch64.exe",
  },
  {
    platform: "Linux (ARM)",
    file: "Elysium-aarch64.AppImage",
    url: process.env.NEXT_PUBLIC_DOWNLOAD_LINUX_ARM_URL || "https://elysiumrs.com/downloads/Elysium-aarch64.AppImage",
  },
];

export default function PlayPage() {
  return (
    <>
      <PageHeader title={`Play ${SITE.name}`}>
        Download the Elysium launcher, hit Play, and it downloads the game client, matches it to this server
        and starts it — no third-party proxy in the chain.
      </PageHeader>
      <div className="mx-auto max-w-4xl space-y-6 px-4 py-12">
        <section className="panel prose-osrs p-6">
          <h2 className="heading mt-0 text-xl font-bold">How to play</h2>
          <ol className="mt-3 list-decimal space-y-2 pl-5 text-sm text-mist">
            <li>
              <Link href="/register">Create an account</Link> on this website.
            </li>
            <li>Download an installer below (or the Jar).</li>
            <li>Open the launcher, press Play, wait for the client download, then log in.</li>
          </ol>
          <p className="mt-4 text-sm text-mist-dim">
            Jar: <code className="text-star-300">java -jar Elysium.jar</code>. The macOS downloads are signed and
            notarized by Apple, so they open without a Gatekeeper warning. Uninstall any old Elysium/Unethicalite launcher
            first so you are not launching a stale copy.
          </p>
        </section>

        <div className="grid gap-4 sm:grid-cols-2">
          {DOWNLOADS.map((d) => (
            <DownloadCard key={d.platform} {...d} />
          ))}
        </div>

        <section className="panel prose-osrs p-6">
          <h2 className="heading mt-0 text-xl font-bold">Other builds</h2>
          <p className="mt-1 text-sm">
            For older 32-bit Windows, Windows on ARM, and ARM Linux. Every build installs the same launcher and
            client as the ones above.
          </p>
          <ul className="mt-4 list-none space-y-3 pl-0">
            {OTHER_BUILDS.map((b) => (
              <li key={b.platform} className="flex flex-wrap items-baseline gap-x-3 gap-y-1 text-sm">
                <span className="font-display text-star-300">{b.platform}</span>
                <a href={b.url} download className="underline underline-offset-2 hover:text-accent-hover">
                  {b.file}
                </a>
              </li>
            ))}
          </ul>
        </section>

        <div className="panel border-danger/40 p-5 text-sm text-mist-dim">
          <p className="font-display font-bold text-danger">Stay safe</p>
          <p className="mt-2">Only download from this page. Staff will never ask for your password.</p>
        </div>
      </div>
    </>
  );
}

function DownloadCard({
  platform,
  detail,
  action,
  url,
  primary,
}: {
  platform: string;
  detail: string;
  action: string;
  url?: string;
  primary?: boolean;
}) {
  return (
    <section className={`panel flex flex-col gap-4 p-6${primary ? " ring-1 ring-star-500/50" : ""}`}>
      <div>
        <h2 className="heading text-xl font-bold">{platform}</h2>
        <p className="mt-1 text-sm text-mist-dim">{detail}</p>
      </div>
      {url ? (
        <a href={url} className="btn-primary mt-auto" download>
          {action}
        </a>
      ) : (
        <span className="btn-secondary mt-auto cursor-not-allowed opacity-60" aria-disabled="true">
          Coming soon
        </span>
      )}
    </section>
  );
}
