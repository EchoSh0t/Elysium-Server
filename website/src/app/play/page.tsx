import type { Metadata } from "next";
import Link from "next/link";
import { PageHeader } from "@/components/PageHeader";
import { SITE } from "@/lib/site";

export const metadata: Metadata = { title: "Play" };

const DOWNLOADS = [
  {
    platform: "Jar",
    detail: "Works everywhere — hub jar (Java 17+). Same client as the installers",
    url: process.env.NEXT_PUBLIC_DOWNLOAD_JAR_URL || "https://elysiumrs.com/downloads/Elysium.jar",
    primary: true,
  },
  {
    platform: "Windows",
    detail: "ElysiumSetup.exe — hub + pinned 242 client",
    url: process.env.NEXT_PUBLIC_DOWNLOAD_WINDOWS_URL || "https://elysiumrs.com/downloads/ElysiumSetup.exe",
  },
  {
    platform: "macOS",
    detail: "Apple Silicon .dmg — signed and notarized",
    url: process.env.NEXT_PUBLIC_DOWNLOAD_MACOS_URL || "https://elysiumrs.com/downloads/Elysium-aarch64.dmg",
  },
  {
    platform: "macOS (Intel)",
    detail: "Intel .dmg — signed and notarized",
    url: process.env.NEXT_PUBLIC_DOWNLOAD_MACOS_INTEL_URL || "https://elysiumrs.com/downloads/Elysium-x64.dmg",
  },
  {
    platform: "Linux",
    detail: "AppImage — hub + pinned 242 client",
    url: process.env.NEXT_PUBLIC_DOWNLOAD_LINUX_URL || "https://elysiumrs.com/downloads/Elysium.AppImage",
  },
];

export default function PlayPage() {
  return (
    <>
      <PageHeader title={`Play ${SITE.name}`}>
        Download the Elysium hub, hit Play, and it installs the pinned client (RuneLite 1.13.6 for revision 242),
        patches it against this server&apos;s jav_config and starts it — no third-party proxy in the chain.
      </PageHeader>
      <div className="mx-auto max-w-4xl space-y-6 px-4 py-12">
        <section className="panel prose-osrs p-6">
          <h2 className="heading mt-0 text-xl font-bold">How to play</h2>
          <ol className="mt-3 list-decimal space-y-2 pl-5 text-sm text-mist">
            <li>
              <Link href="/register">Create an account</Link> on this website.
            </li>
            <li>Download an installer below (or the Jar).</li>
            <li>Open the hub, press Play, wait for the client update, then log in.</li>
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
  url,
  primary,
}: {
  platform: string;
  detail: string;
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
          Download for {platform}
        </a>
      ) : (
        <span className="btn-secondary mt-auto cursor-not-allowed opacity-60" aria-disabled="true">
          Coming soon
        </span>
      )}
    </section>
  );
}
