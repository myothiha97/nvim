export interface User {
  id: number;
  email: string;
}

export class UserRepository {
  findUserByEmail(email: string): User | undefined {
    return { id: 1, email };
  }
}

export function handleRequest(userService: UserService): string {
  const ctx = { requestId: "r1" };
  const requestCount = 3;
  const items = [1, 2, 3];
  const response = userService.repository.findUserByEmail("a@b.c");
  // E2E
  return String(ctx.requestId) + requestCount + items.length + response?.email;
}

export class UserService {
  constructor(public repository: UserRepository) {}
}
