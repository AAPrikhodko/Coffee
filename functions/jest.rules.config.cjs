/**
 * Jest config for security-rules tests (C136).
 *
 * Kept apart from `jest.config.cjs` because these specs need the
 * Firestore and Storage emulators: run them with `npm run test:rules`,
 * which starts the emulators around jest. `npm test` stays
 * emulator-free.
 */
module.exports = {
  preset: "ts-jest",
  testEnvironment: "node",
  roots: ["<rootDir>/rules-tests"],
  testMatch: ["**/*.test.ts"],
  transform: {
    "^.+\\.tsx?$": [
      "ts-jest",
      { tsconfig: "<rootDir>/rules-tests/tsconfig.json", useESM: false },
    ],
  },
  testTimeout: 20000,
};
