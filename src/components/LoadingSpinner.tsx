type LoadingSpinnerProps = {
  size?: number;
  className?: string;
};

export default function LoadingSpinner({
  size = 4,
  className = "",
}: LoadingSpinnerProps) {
  const pixelSize = size * 4;
  return (
    <div className={`flex justify-center items-center ${className}`}>
      <div
        style={{ width: `${pixelSize}px`, height: `${pixelSize}px` }}
        className="border-2 border-gray-200 border-t-primary rounded-full animate-spin shrink-0"
        role="status"
        aria-label="Chargement"
      />
    </div>
  );
}
