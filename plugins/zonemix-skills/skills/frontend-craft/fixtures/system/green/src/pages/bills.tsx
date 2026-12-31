export const Bills = ({ total }: { total: number }) => <p className="flex items-center gap-4 p-2">{total.toLocaleString()}</p>;
