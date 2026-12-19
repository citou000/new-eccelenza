const date = new Date().getFullYear();

export default function Footer() {
  return (
    <>
      <footer className="w-full max-w-5xl mx-auto text-center py-4 text-xs text-gray-400 border-t border-gray-200 mt-8">
        © {date} Eccelenza — Gestion d'inventaire d'optique
      </footer>
    </>
  );
}
