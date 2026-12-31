import { Link } from 'react-router';

export function FindingRow({ id, title }: { id: string; title: string }) {
  return (
    <tr>
      <td>
        <Link /* red */ to={`/findings/${id}`}>{title}</Link>
      </td>
    </tr>
  );
}
