export const secret = process.env.FREECITY_TICKET_SECRET;
export const servers = (process.env.FREECITY_GAME_SERVERS ?? "").split(",").map((s) => s.trim()).filter(Boolean);
