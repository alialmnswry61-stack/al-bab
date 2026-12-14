import { getMessaging } from "firebase-admin/messaging";
import { logger } from "firebase-functions";
import { db } from "./common";

/** Sends a push notification to every device token stored on the user. */
export async function pushToUser(
  collection: "merchants" | "couriers",
  uid: string,
  title: string,
  body: string,
  data: Record<string, string> = {},
): Promise<void> {
  void collection; // tokens live in devices/{uid} for both roles
  const snap = await db.collection("devices").doc(uid).get();
  const tokens: string[] = snap.get("tokens") ?? [];
  if (tokens.length === 0) return;
  try {
    await getMessaging().sendEachForMulticast({
      tokens,
      notification: { title, body },
      data,
      android: { priority: "high", notification: { sound: "default", channelId: "orders" } },
      apns: { payload: { aps: { sound: "default" } } },
    });
  } catch (err) {
    logger.warn("push failed", { uid, err });
  }
}
