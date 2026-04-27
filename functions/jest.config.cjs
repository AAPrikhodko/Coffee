/**
 * Jest config for Cloud Functions tests.
 *
 * We use ts-jest directly (rather than the Babel transformer) so
 * tests share the exact same TypeScript settings as production
 * code: a `noUnused*` violation in a test fails compile, just like
 * in `src/`.
 *
 * `useESM: false` and the `.js` import suffix mapping mirror the
 * commonjs runtime our Cloud Functions actually run in — tests
 * exercise the same module resolution path as production.
 */
module.exports = {
  preset: "ts-jest",
  testEnvironment: "node",
  roots: ["<rootDir>/src"],
  testMatch: ["**/*.test.ts"],
  moduleNameMapper: {
    "^(\\.{1,2}/.*)\\.js$": "$1",
  },
  transform: {
    "^.+\\.tsx?$": [
      "ts-jest",
      {
        tsconfig: "<rootDir>/tsconfig.json",
        useESM: false,
      },
    ],
  },
  clearMocks: true,
};
