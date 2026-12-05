import React from 'react';
import { cn } from '../ui/utils';

interface EmptyStateProps {
  icon?: React.ReactNode;
  title: string;
  description?: string;
  action?: React.ReactNode;
  className?: string;
  compact?: boolean;
}

export function EmptyState({
  icon,
  title,
  description,
  action,
  className,
  compact = false,
}: EmptyStateProps) {
  return (
    <div
      className={cn(
        'flex flex-col items-center justify-center text-center text-gray-400',
        compact ? 'py-10 px-4' : 'py-20 px-4',
        className,
      )}
    >
      {icon && (
        <div
          className="w-16 h-16 rounded-2xl flex items-center justify-center mx-auto mb-4"
          style={{ background: '#007BFF10' }}
        >
          <span style={{ color: '#007BFF' }}>{icon}</span>
        </div>
      )}
      <p className="text-base font-medium text-gray-500 mb-1">{title}</p>
      {description && <p className="text-sm text-gray-400 max-w-sm mb-1">{description}</p>}
      {action && <div className="mt-5">{action}</div>}
    </div>
  );
}
