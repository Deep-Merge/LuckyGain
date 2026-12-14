/// <reference types="vite/client" />

interface LuckygainDesktop {
  saveBackup(
    bytes: Uint8Array,
    suggestedName: string,
  ): Promise<string | null>;
  helloAvailable(): Promise<boolean>;
  helloUnlock(): Promise<"verified" | "canceled" | "failed" | "unavailable">;
}

interface Window {
  luckygain?: LuckygainDesktop;
}

declare module "*.sql?raw" {
  const content: string;
  export default content;
}
