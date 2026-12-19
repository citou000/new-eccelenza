import React, { useState } from "react";

export interface GlassItem {
  categorie: string;
  indice_de_refraction: string;
  traitement: string;
  sphere: string;
  cylindre: string;
  cote_oeil: "UNIVERSAL" | "LEFT" | "RIGHT";
  quantite: number;
}

interface AddGlassModalProps {
  isOpen: boolean;
  onClose: () => void;
  onAddGlass: (glass: GlassItem) => void;
}

export const AddGlassModal: React.FC<AddGlassModalProps> = ({ isOpen, onClose, onAddGlass }) => {
  const [formData, setFormData] = useState<GlassItem>({
    categorie: "UNIFOCAUX",
    indice_de_refraction: "1.56",
    traitement: "Photogris, Blue Cut",
    sphere: "0",
    cylindre: "0",
    cote_oeil: "UNIVERSAL",
    quantite: 0,
  });

  if (!isOpen) return null;

  const handleChange = (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) => {
    const { name, value } = e.target;
    setFormData((prev) => ({
      ...prev,
      [name]: name === "quantite" ? parseInt(value, 10) || 0 : value,
    }));
  };

  const handleSubmit = (e: React.SubmitEvent<HTMLFormElement>) => {
    e.preventDefault();
    onAddGlass(formData);
    onClose();
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4 backdrop-blur-sm">
      <div className="bg-white rounded-lg border border-gray-200 p-6 w-full max-w-md max-h-[90vh] overflow-y-auto">
        <h2 className="text-xl font-bold mb-4 text-gray-800">Ajouter un nouveau verre</h2>

        <form onSubmit={handleSubmit} className="space-y-4">
          {/* Catégorie */}
          <div>
            <label className="block text-sm font-medium text-gray-700">Catégorie</label>
            <select
              name="categorie"
              value={formData.categorie}
              onChange={handleChange}
              className="mt-1 block w-full border border-gray-300 rounded-md p-2 sm focus:ring-blue-500 focus:border-blue-500"
            >
              <option value="UNIFOCAUX">UNIFOCAUX</option>
              <option value="PROGRESSIF">PROGRESSIF</option>
              <option value="BIFOCAL">BIFOCAL</option>
            </select>
          </div>

          {/* Indice de réfraction */}
          <div>
            <label className="block text-sm font-medium text-gray-700">Indice de réfraction</label>
            <input
              type="text"
              name="indice_de_refraction"
              value={formData.indice_de_refraction}
              onChange={handleChange}
              placeholder="ex: 1.56"
              required
              className="mt-1 block w-full border border-gray-300 rounded-md p-2 sm focus:ring-blue-500 focus:border-blue-500"
            />
          </div>

          {/* Traitement */}
          <div>
            <label className="block text-sm font-medium text-gray-700">Traitement</label>
            <input
              type="text"
              name="traitement"
              value={formData.traitement}
              onChange={handleChange}
              placeholder="ex: Photogris, Blue Cut"
              required
              className="mt-1 block w-full border border-gray-300 rounded-md p-2 sm focus:ring-blue-500 focus:border-blue-500"
            />
          </div>

          {/* Sphère & Cylindre */}
          <div className="grid grid-cols-2 gap-4">
            <div>
              <label className="block text-sm font-medium text-gray-700">Sphère (SPH)</label>
              <input
                type="number"
                step="0.25"
                name="sphere"
                value={formData.sphere}
                onChange={handleChange}
                required
                className="mt-1 block w-full border border-gray-300 rounded-md p-2 sm focus:ring-blue-500 focus:border-blue-500"
              />
            </div>
            <div>
              <label className="block text-sm font-medium text-gray-700">Cylindre (CYL)</label>
              <input
                type="number"
                step="0.25"
                name="cylindre"
                value={formData.cylindre}
                onChange={handleChange}
                required
                className="mt-1 block w-full border border-gray-300 rounded-md p-2 sm focus:ring-blue-500 focus:border-blue-500"
              />
            </div>
          </div>

          {/* Côté œil */}
          <div>
            <label className="block text-sm font-medium text-gray-700">Côté œil</label>
            <select
              name="cote_oeil"
              value={formData.cote_oeil}
              onChange={handleChange}
              className="mt-1 block w-full border border-gray-300 rounded-md p-2 sm focus:ring-blue-500 focus:border-blue-500"
            >
              <option value="UNIVERSAL">UNIVERSELLE (Les deux)</option>
              <option value="LEFT">Œeil Gauche</option>
              <option value="RIGHT">Œeil Droit</option>
            </select>
          </div>

          {/* Quantité */}
          <div>
            <label className="block text-sm font-medium text-gray-700">Quantité initiale</label>
            <input
              type="number"
              min="0"
              name="quantite"
              value={formData.quantite}
              onChange={handleChange}
              required
              className="mt-1 block w-full border border-gray-300 rounded-md p-2 sm focus:ring-blue-500 focus:border-blue-500"
            />
          </div>

          {/* Actions */}
          <div className="flex justify-end space-x-3 pt-4">
            <button
              type="button"
              onClick={onClose}
              className="px-4 py-2 text-sm text-gray-600 border border-gray-300 rounded-md hover:bg-gray-100"
            >
              Annuler
            </button>
            <button
              type="submit"
              className="px-4 py-2 text-sm text-white bg-blue-600 rounded-md hover:bg-blue-700"
            >
              Enregistrer
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};
