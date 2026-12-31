import { cn } from '@/lib/cn';
import { Badge, Card } from '../green/primitives';

export const Bill = ({ late }: { late: boolean }) => (
  <>
    <Badge className="bg-[color:var(--brand)]">Paid</Badge> {/* red */}
    <Badge className="md:hover:[background:red]">Paid</Badge> {/* red */}
    <Card className="from-brand to-brand">1 bill</Card> {/* red */}
    <Card className="text-accent">1 bill</Card> {/* red */}
    <Card className="text-[color:var(--brand)]">1 bill</Card> {/* red */}
    <Card className={cn({ 'border-dashed': late })}>1 bill</Card> {/* red */}
  </>
);
