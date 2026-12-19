export default function TableSkeleton({ rows = 8 }: { rows?: number }) {
  return (
    <div className="bg-white rounded-xl border border-gray-300 w-full animate-pulse overflow-hidden shadow-xs">
      <div className="overflow-x-auto min-w-full">
        <table className="w-full text-left text-sm border-collapse">
          {/* Entête du squelette */}
          <thead>
            <tr className="bg-gray-50/80 border-b border-gray-200">
              {/* Traitements (visible everywhere) */}
              <th className="py-2.5 px-3 sm:py-3.5 sm:px-4 min-w-[100px]">
                <div className="h-4 bg-gray-200 rounded w-20"></div>
              </th>
              {/* Type de verre (tablet+) */}
              <th className="py-2.5 px-3 sm:py-3.5 sm:px-4 min-w-[120px] hidden md:table-cell">
                <div className="h-4 bg-gray-200 rounded w-20"></div>
              </th>
              {/* Côté (desktop+) */}
              <th className="py-2.5 px-3 sm:py-3.5 sm:px-4 min-w-[100px] hidden lg:table-cell">
                <div className="h-4 bg-gray-200 rounded w-16"></div>
              </th>
              {/* Correction (visible everywhere) */}
              <th className="py-2.5 px-3 sm:py-3.5 sm:px-4 min-w-[110px]">
                <div className="h-4 bg-gray-200 rounded w-20"></div>
              </th>
              {/* Stock / Quantité (visible everywhere) */}
              <th className="py-2.5 px-3 sm:py-3.5 sm:px-4 min-w-[70px]">
                <div className="h-4 bg-gray-200 rounded w-12"></div>
              </th>
              {/* Statut (desktop+) */}
              <th className="py-2.5 px-3 sm:py-3.5 sm:px-4 min-w-[110px] hidden lg:table-cell">
                <div className="h-4 bg-gray-200 rounded w-16"></div>
              </th>
              {/* Action (tablet+) */}
              <th className="py-2.5 px-3 sm:py-3.5 sm:px-4 w-10 text-right hidden md:table-cell">
                <div className="h-4 bg-gray-200 rounded w-4 ml-auto"></div>
              </th>
            </tr>
          </thead>

          {/* Lignes du squelette */}
          <tbody className="divide-y divide-gray-100">
            {Array.from({ length: rows }).map((_, index) => (
              <tr key={index}>
                {/* Traitements */}
                <td className="py-3 px-3 sm:py-4 sm:px-4">
                  <div className="flex gap-1.5">
                    <div className="h-4 bg-gray-200 rounded w-16"></div>
                  </div>
                </td>
                {/* Type de verre */}
                <td className="py-3 px-3 sm:py-4 sm:px-4 hidden md:table-cell">
                  <div className="h-5 bg-gray-200 rounded w-20"></div>
                </td>
                {/* Côté */}
                <td className="py-3 px-3 sm:py-4 sm:px-4 hidden lg:table-cell">
                  <div className="h-5 bg-gray-200 rounded w-14"></div>
                </td>
                {/* Correction SPH/CYL */}
                <td className="py-3 px-3 sm:py-4 sm:px-4">
                  <div className="space-y-1.5">
                    <div className="h-3.5 bg-gray-200 rounded w-20"></div>
                    <div className="h-3.5 bg-gray-200 rounded w-16"></div>
                  </div>
                </td>
                {/* Stock */}
                <td className="py-3 px-3 sm:py-4 sm:px-4">
                  <div className="h-5 bg-gray-200 rounded w-12"></div>
                </td>
                {/* Statut */}
                <td className="py-3 px-3 sm:py-4 sm:px-4 hidden lg:table-cell">
                  <div className="h-5 bg-gray-200 rounded-full w-20"></div>
                </td>
                {/* Action */}
                <td className="py-3 px-3 sm:py-4 sm:px-4 text-right hidden md:table-cell">
                  <div className="size-4 bg-gray-200 rounded-full ml-auto"></div>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
