// Firebase HTTP v1 targets an FCM registration token, not an Installation ID.
export function fcmMessage(token, title, body, kind, action, notificationId, imageUrl, actionTarget) {
  const data = {kind};
  if (kind === 'admin_message' && ['tasks', 'campaigns', 'wallet', 'support', 'updates'].includes(action)) data.action = action;
  if (data.action && typeof notificationId === 'string' && /^[0-9a-f-]{36}$/i.test(notificationId)) data.notification_id = notificationId;
  if (data.action && ['tasks', 'campaigns'].includes(data.action) && typeof actionTarget === 'string' && /^[0-9a-f-]{36}$/i.test(actionTarget)) data.action_target = actionTarget;
  const notification = {title, body};
  if (kind === 'admin_message' && typeof imageUrl === 'string' && imageUrl.startsWith('https://')) notification.image = imageUrl;
  return {message: {token, notification, data,
    android: {priority: 'HIGH', notification: {channel_id: 'freelan_updates', sound: 'default'}}}};
}
