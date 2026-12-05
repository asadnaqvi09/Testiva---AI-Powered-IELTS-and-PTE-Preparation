import React from 'react';
import { ArrowRight } from 'lucide-react';
import { cn } from '../ui/utils';

interface StatCardProps {
  icon: React.ReactNode;
  label: string;
  value: string | number;
  sub: string;
  color: string;
  onClick?: () => void;
  className?: string;
}

export function StatCard({
  icon,
  label,
  value,
  sub,
  color,
  onClick,
  className,
}: StatCardProps) {
  return (
    <div
      role={onClick ? 'button' : undefined}
      tabIndex={onClick ? 0 : undefined}
      onClick={onClick}
      onKeyDown={
        onClick
          ? (e) => {
              if (e.key === 'Enter' || e.key === ' ') {
                e.preventDefault();
                onClick();
              }
            }
          : undefined
      }
      className={cn(
        'bg-white rounded-xl p-5 border shadow-sm flex items-start gap-4 transition-all duration-200',
        onClick &&
          'cursor-pointer hover:shadow-md hover:-translate-y-0.5 active:scale-[0.99]',
        className,
      )}
      style={{ borderColor: '#E5E7EB' }}
    >
      <div
        className="w-11 h-11 rounded-xl flex items-center justify-center flex-shrink-0"
        style={{ background: `${color}18` }}
      >
        <span style={{ color }}>{icon}</span>
      </div>
      <div className="flex-1 min-w-0">
        <p className="text-sm text-gray-500 font-medium">{label}</p>
        <p className="font-bold mt-0.5" style={{ color: '#1A1A1A', fontSize: '24px' }}>
          {value}
        </p>
        <p className="text-xs text-gray-400 mt-0.5">{sub}</p>
      </div>
      {onClick && <ArrowRight size={16} className="text-gray-300 flex-shrink-0 mt-1" />}
    </div>
  );
}
