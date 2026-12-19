export interface LensTreatmentCombination {
  LensType: string;
  treatments: string[];
}
export const treatmentCombination: LensTreatmentCombination[] = [
  {
    LensType: "Tous",
    treatments: ["Blanc blue cut", "Photogray blue cut", "Photogray HMC"],
  },
  {
    LensType: "unifocaux",
    treatments: ["Blanc blue cut", "Photogray blue cut", "Photogray HMC"],
  },
  {
    LensType: "progressif",
    treatments: ["Photogray blue cut", "Photogray HMC"],
  },
];
