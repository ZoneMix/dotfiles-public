type Row = { id: string; name: string; errors: number };

export const Rows = ({ rows, selected }: { rows: Row[]; selected: string }) => (
  <table className="bg-pair-card">
    <tbody>
      {rows.map((row) => (
        <tr key={row.id} className={row.id === selected ? 'bg-pair-hover' : undefined} aria-selected={row.id === selected}>
          <td>{row.name}</td>
          <td className="text-pair-danger">{row.errors}</td>
        </tr>
      ))}
    </tbody>
  </table>
);
