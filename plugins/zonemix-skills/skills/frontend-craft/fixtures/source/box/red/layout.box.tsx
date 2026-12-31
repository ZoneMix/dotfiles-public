import type { ReactNode } from 'react';

export const Toolbar = ({ children }: { children: ReactNode }) => (
  <div className="flex gap-2"> {/* red */}
    <nav aria-label="Runs">{children}</nav> {/* red */}
  </div>
);
