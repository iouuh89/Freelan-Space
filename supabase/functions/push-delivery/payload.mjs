// Firebase HTTP v1 targets an FCM registration token, not an Installation ID.
export function fcmMessage(token, title, body, kind, action) {
  const data = {kind};
  if (kind === 'admin_message' && ['tasks', 'campaigns', 'wallet', 'support', 'updates'].includes(action)) data.action = action;
  return {message: {token, notification: {title, body}, data,
    android: {priority: 'HIGH', notification: {channel_id: 'freelan_updates', sound: 'default'}}}};
}
