export const Plans = ({ price }: { price: number }) => <p className="flex items-center gap-4 p-2">{price.toLocaleString()}</p>;
