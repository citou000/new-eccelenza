export const REFRACTION_INDICES = [
  { label: "1.50", value: "1.50" },
  { label: "1.56", value: "1.56" },
  { label: "1.59", value: "1.59" },
  { label: "1.60", value: "1.60" },
  { label: "1.60 MR8", value: "1.60 MR8" },
  { label: "1.67", value: "1.67" },
  { label: "1.67 MR8", value: "1.67 MR8" },
  { label: "1.74", value: "1.74" },
  { label: "1.74 MR8", value: "1.74 MR8" },
] as const;

export type RefractionIndex = (typeof REFRACTION_INDICES)[number]["value"];
