import { Select, SelectContent, SelectItem } from '@acme/ui';

export const Filters = () => (
  <>
    <Select name="plan"> {/* red */}
      <option value="month">Monthly</option>
      <option value="year">Yearly</option>
    </Select>
    <Select name="access"> {/* red */}
      <SelectContent>
        <SelectItem value="read">Read</SelectItem>
        <SelectItem value="write">Write</SelectItem>
        <SelectItem value="admin">Admin</SelectItem>
      </SelectContent>
    </Select>
    <Select name="zone" options={['UTC', 'Local']} /> {/* red */}
  </>
);
