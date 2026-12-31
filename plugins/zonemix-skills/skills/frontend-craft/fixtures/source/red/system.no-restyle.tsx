import { cn } from '@/lib/cn';
import { Badge, Card as Panel } from '../green/primitives';
import * as Menu from '../green/primitives/Menu';

export const Bill = ({ late }: { late: boolean }) => (
  <>
    <Badge className="ms-2 bg-card">Paid</Badge> {/* red */}
    <Panel className={cn('w-full', late && 'hover:shadow-lg')}>1 bill</Panel> {/* red */}
    <Menu.Item className={`col-span-2 rounded-${late ? 'md' : 'sm'}`}>Open bill</Menu.Item> {/* red */}
    <Badge style={{ marginLeft: 8, borderRadius: 4 }}>Late</Badge> {/* red */}
  </>
);
