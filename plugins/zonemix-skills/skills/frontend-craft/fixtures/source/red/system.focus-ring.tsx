import { cn } from '@/lib/cn';

export const Links = ({ on }: { on: boolean }) => (
  <nav>
    <a className="underline focus-visible:ring-2" href="/runs">Runs</a> {/* red */}
    <a className={cn('underline', on && 'dark:focus:outline-none')} href="/hosts">Hosts</a> {/* red */}
  </nav>
);
