import { setGlobalOptions } from "firebase-functions/options";

/** Closest Cloud Functions region to Iraq with full support. Change before the first deploy. */
export const REGION = "europe-west1";

setGlobalOptions({ region: REGION, maxInstances: 10 });
