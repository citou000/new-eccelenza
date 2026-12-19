const LENS_DESIGN_LABELS: Record<string, string> = {
  ANCOR_1_50: "Ancor 1.50",
  ANCOR_1_56: "Ancor 1.56",
  DRIVE_ON: "Drive On",
  ECOVIEW: "EcoView",
  GENIUS: "Genius",
  MATRIX_HD: "Matrix HD",
  NEXUS_4D_BALANCED: "Nexus 4D Balanced",
  NEXUS_4D_FAR: "Nexus 4D Far",
  NEXUS_4D_INT: "Nexus 4D Intermediate",
  NEXUS_4D_NEAR: "Nexus 4D Near",
  NOVUM_NG: "Novum NG",
  NUCLEO_5D_BALANCED: "Nucleo 5D Balanced",
  NUCLEO_5D_DRIVE: "Nucleo 5D Drive",
  NUCLEO_5D_FAR: "Nucleo 5D Far",
  NUCLEO_5D_NEAR: "Nucleo 5D Near",
  NUCLEO_5D_PILOT: "Nucleo 5D Pilot",
  NUCLEO_5D_SPORT: "Nucleo 5D Sport",
  SPORTIVE: "Sportive",
  TRION_3D_II: "Trion 3D II",
  VENTRO: "Ventro",
};

export function getLensDesignLabel(value: string | null): string | null {
  if (!value) return null;

  return (
    LENS_DESIGN_LABELS[value] ??
    value
      .split("_")
      .filter(Boolean)
      .map((part) => (part.length <= 2 ? part : `${part[0]}${part.slice(1).toLowerCase()}`))
      .join(" ")
  );
}
