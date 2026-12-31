import { cn } from '@/lib/cn';
import { Badge, Card, Table } from './primitives';
import { cardVariants } from './primitives/card-variants';

export const Bill = ({ variant, tab }: { variant: string; tab: string }) => (
  <>
    <Badge className={cn('mt-4', variant === 'outline' && 'w-full')}>Paid</Badge>
    <Badge className={cn('mt-4', tab === 'text' ? 'w-full' : 'w-auto')}>Paid</Badge>
    <Card className={cardVariants({ variant: 'outline' })}>1 bill</Card>
    <Table className="border-collapse border-spacing-2" />
    <Card className="text-body text-(length:--size-body) text-sm/6">1 bill</Card>
    <Card className="mt-4 text-[length:var(--size-body)] [grid-area:side]" footerClassName="bg-card">1 bill</Card>
  </>
);
