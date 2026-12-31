import { Select, SelectItem } from '@acme/ui';

export const Filters = ({ teams, zones }: { teams: string[]; zones: string[] }) => (
  <>
    <Select name="severity">
      <option>Critical</option>
      <option>High</option>
      <option>Medium</option>
      <option>Low</option>
    </Select>
    <Select name="team">
      <SelectItem value="all">All teams</SelectItem>
      <SelectItem value="mine">My teams</SelectItem>
      {teams.map((t) => <SelectItem key={t} value={t}>{t}</SelectItem>)}
    </Select>
    <Select name="zone" options={['UTC', 'Local', ...zones]} />
    <Select name="days" multiple options={['Weekdays', 'Weekends']} />
  </>
);
