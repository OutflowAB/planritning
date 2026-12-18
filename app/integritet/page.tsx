import type { Metadata } from "next";

import { PRODUCT_NAME, TENANT } from "@/lib/brand";

export const metadata: Metadata = {
  title: `Integritetspolicy · ${PRODUCT_NAME}`,
  description: `Så hanterar ${PRODUCT_NAME} och appen SM Skanner dina personuppgifter.`,
};

const CONTROLLER = {
  name: "Outflow AB",
  orgNumber: "559489-7794",
  email: "admin@outflow.se",
};

const UPDATED = "2026-12-18";

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <section className="mt-8">
      <h2 className="text-lg font-semibold text-stone-900">{title}</h2>
      <div className="mt-2 space-y-3 text-[15px] leading-relaxed text-stone-700">{children}</div>
    </section>
  );
}

export default function PrivacyPage() {
  return (
    <main className="mx-auto w-full max-w-2xl px-4 py-12 sm:px-6">
      <h1 className="text-2xl font-semibold tracking-tight text-stone-900">Integritetspolicy</h1>
      <p className="mt-2 text-sm text-stone-500">Senast uppdaterad {UPDATED}</p>

      <p className="mt-6 text-[15px] leading-relaxed text-stone-700">
        Den här policyn gäller webbtjänsten {PRODUCT_NAME} och iPhone-appen SM Skanner. Tjänsten
        används av {TENANT.name} för att ladda upp, rita om och hantera planritningar. Appen
        skannar rum med iPhonens LiDAR-sensor och skickar skanningen till webbtjänsten.
      </p>

      <Section title="Personuppgiftsansvarig">
        <p>
          {CONTROLLER.name}, org.nr {CONTROLLER.orgNumber}. Kontakt:{" "}
          <a className="underline" href={`mailto:${CONTROLLER.email}`}>
            {CONTROLLER.email}
          </a>
          .
        </p>
      </Section>

      <Section title="Vilka uppgifter vi behandlar">
        <ul className="list-disc space-y-1 pl-5">
          <li>
            <strong>Inloggning:</strong> e-postadressen och lösenordet du loggar in med. Tjänsten har
            inte individuella konton; inloggningsuppgifterna delas ut av den organisation som
            använder tjänsten. Lösenordet skickas bara vid inloggning och sparas inte i appen.
          </li>
          <li>
            <strong>Innehåll du laddar upp eller skannar:</strong> planritningar och bilder du
            laddar upp, samt skanningar från appen (rummens form, väggar, dörrar, fönster, ytor
            och en 3D-modell med färger från kameran). Det kan visa hur en bostad ser ut inuti.
          </li>
          <li>
            <strong>Sparat i appen:</strong> webbtjänstens adress, din e-postadress och om du är
            inloggad. Det ligger lokalt på telefonen och används bara för att du inte ska behöva
            skriva in dem igen.
          </li>
          <li>
            <strong>Inloggningskaka:</strong> efter inloggning sparas en signerad kaka (cookie)
            som håller dig inloggad i sju dagar. Vi använder inga reklam- eller spårningskakor.
          </li>
        </ul>
      </Section>

      <Section title="Varför vi behandlar dem">
        <p>
          För att kunna logga in dig, ta emot dina skanningar och uppladdningar och göra om dem
          till planritningar. Rättslig grund är att behandlingen behövs för att tillhandahålla
          tjänsten till dig och din arbetsgivare (avtal) och vårt berättigade intresse av att
          hålla tjänsten säker.
        </p>
        <p>Vi säljer inte uppgifter och använder dem inte för reklam eller spårning.</p>
      </Section>

      <Section title="Kamera och LiDAR">
        <p>
          Appen använder kameran och LiDAR-sensorn för att mäta upp rum. Bilderna och
          mätningarna bearbetas på telefonen. Det som skickas vidare är skanningen du själv väljer
          att skicka till webbtjänsten, eller en fil du delar. Appen skickar ingenting förrän du
          trycker på knappen.
        </p>
      </Section>

      <Section title="Vilka vi delar uppgifter med">
        <ul className="list-disc space-y-1 pl-5">
          <li>
            <strong>Supabase</strong>, som lagrar konton, uppladdade filer och planritningar
            (databas- och fillagring).
          </li>
          <li>
            <strong>OpenAI</strong>, som får de bilder du väljer att bearbeta med
            bildfunktionerna, för att rita om dem som planritningar.
          </li>
        </ul>
        <p>
          Supabase lagrar uppgifterna inom EU. Dessa företag behandlar uppgifterna för vår räkning
          och får inte använda dem till något annat. OpenAI kan behandla bilderna utanför
          EU/EES, då med lämpliga skyddsåtgärder såsom EU-kommissionens standardavtalsklausuler.
          Vi lämnar inte ut uppgifter i övrigt, utom när lag kräver det.
        </p>
      </Section>

      <Section title="Hur länge vi sparar uppgifterna">
        <p>
          Uppladdningar, skanningar och planritningar sparas tills du eller en administratör
          raderar dem i tjänsten, eller tills tjänsten avslutas. Inloggningsuppgifter finns kvar så länge
          organisationen använder tjänsten.
        </p>
      </Section>

      <Section title="Dina rättigheter">
        <p>
          Du har rätt att få veta vilka uppgifter vi har om dig, få fel rättade, få uppgifter
          raderade, invända mot behandling och få ut dina uppgifter. Mejla{" "}
          <a className="underline" href={`mailto:${CONTROLLER.email}`}>
            {CONTROLLER.email}
          </a>
          . Du kan också lämna klagomål till Integritetsskyddsmyndigheten (IMY), imy.se.
        </p>
      </Section>

      <Section title="Ändringar">
        <p>
          Om vi ändrar policyn publiceras den nya versionen här med nytt datum.
        </p>
      </Section>
    </main>
  );
}
