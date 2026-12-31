import type { ReactNode } from 'react';

export const Popover = ({ children }: { children: ReactNode }) => <div popover="auto">{children}</div>;
