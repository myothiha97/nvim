import { useEffect, useState } from "react";

export function Counter({ initialCount }: { initialCount: number }) {
  const [count, setCount] = useState(initialCount);
  const handleClick = () => setCount(count + 1);
  useEffect(() => {}, [count]);
  // HOOK
  return (
    <div>
      {/* E2E */}
    </div>
  );
}
