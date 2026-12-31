export const Search = ({ hint }: { hint: string }) => (
  <label className="block bg-pair-card">
    <span className="text-pair-subtle focus-within:bg-pair-hover">{hint}</span>
    <input className="bg-pair-raised text-pair-ink" />
  </label>
);
