
import { useNavigate } from "react-router";
import { ArrowLeft } from "lucide-react";

type BackButtonProps = {
    to: string;
    label?: string;
};

export default function BackButton({
                                       to,
                                       label = "Retour"
                                   }: BackButtonProps) {
    const navigate = useNavigate();

    return (
        <button
            type="button"
            onClick={() => navigate(to)}
            className="inline-flex items-center gap-2 text-sm font-medium text-gray-600 hover:text-gray-900 hover:bg-gray-100 px-1 py-2 rounded transition-colors"
        >
            <ArrowLeft size={16} />
            {label}
        </button>
    );
}
