import { CountryOptions, MultiSelect, Select, SelectItem, SelectSeparator } from '@acme/ui';

export const Filters = () => (
  <>
    <MultiSelect name="days" options={['Weekdays', 'Weekends']} />
    <Select name="days" isMulti options={['Weekdays', 'Weekends']} />
    <Select name="days" mode="multiple" options={['Weekdays', 'Weekends']} />
    <Select name="country">
      <SelectItem value="us">United States</SelectItem>
      <SelectItem value="ca">Canada</SelectItem>
      <SelectSeparator />
      <CountryOptions />
    </Select>
  </>
);
