import { Avatar } from '@acme/avatar';
import { Badge, Card } from './primitives';

export const Bill = ({ width }: { width: number }) => (
  <Card className="col-span-2 mt-4 w-full text-center" style={{ width }}>
    <Badge className="ms-2 self-end hidden text-sm md:block">Paid</Badge>
    <Avatar className="rounded-full" />
    <p className="text-secondary">Due today</p>
  </Card>
);
