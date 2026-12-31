import { Select, SelectItem, SelectSeparator, SelectTrigger, SelectValue } from '@acme/ui';

export const Plan = () => (
  <Select name="plan"> {/* red */}
    <SelectTrigger><SelectValue /></SelectTrigger>
    <SelectItem value="month">Monthly</SelectItem>
    <SelectSeparator />
    <SelectItem value="year">Yearly</SelectItem>
  </Select>
);
