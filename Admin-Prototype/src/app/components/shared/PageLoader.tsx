import React from 'react';
import { Loader2 } from 'lucide-react';
import { cn } from '../ui/utils';

interface PageLoaderProps {
  message?: string;
  className?: string;
}

export function PageLoader({
  message = 'Loading…',
  className,
}: PageLoaderProps) {
  return (
    <div
      className={cn(
        'flex flex-col items-center justify-center py-24 text-gray-400',
        className,
      )}
    >
      <Loader2 size={36} className="animate-spin text-[#007BFF] mb-3" />
      <p className="text-sm font-medium text-gray-500">{message}</p>
    </div>
  );
}
