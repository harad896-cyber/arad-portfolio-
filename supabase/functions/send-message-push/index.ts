import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { GoogleAuth } from "npm:google-auth-library@9";
const cors = { "Access-Control-Allow-Origin":"*", "Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods":"POST, OPTIONS" };
Deno.serve(async (req: Request) => {
  const respond = (body: unknown, status=200) => new Response(JSON.stringify(body), {status, headers:{...cors,"Content-Type":"application/json"}});
  if (req.method === "OPTIONS") return new Response("ok",{headers:cors});
  if (req.method !== "POST") return respond({error:"method_not_allowed"},405);
  try {
    const url=Deno.env.get("SUPABASE_URL"), anon=Deno.env.get("SUPABASE_ANON_KEY"), serviceKey=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"), raw=Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON");
    if(!url||!anon||!serviceKey||!raw) return respond({error:"push_server_not_configured"},503);
    const authorization=req.headers.get("Authorization")??"";
    if(!authorization.startsWith("Bearer ")) return respond({error:"unauthorized"},401);
    const userClient=createClient(url,anon,{global:{headers:{Authorization:authorization}},auth:{persistSession:false,autoRefreshToken:false}});
    const {data:authData,error:authError}=await userClient.auth.getUser();
    if(authError||!authData.user) return respond({error:"unauthorized"},401);
    const senderId=authData.user.id, body=await req.json().catch(()=>({})), messageId=typeof body.message_id==="string"?body.message_id:"";
    console.info("send-message-push request accepted", { hasMessageId: Boolean(messageId) });
    if(!messageId) return respond({error:"message_id_required"},400);
    const admin=createClient(url,serviceKey,{auth:{persistSession:false,autoRefreshToken:false}});
    const {data:message,error:messageError}=await admin.from("messages").select("id,conversation_id,sender_id,body,message_type").eq("id",messageId).maybeSingle();
    if(messageError||!message) return respond({error:"message_not_found"},404);
    if(message.sender_id!==senderId) return respond({error:"forbidden"},403);
    const {data:senderMember}=await admin.from("conversation_members").select("user_id").eq("conversation_id",message.conversation_id).eq("user_id",senderId).maybeSingle();
    if(!senderMember) return respond({error:"not_a_member"},403);
    const [{data:conversation},{data:memberships}]=await Promise.all([
      admin.from("conversations").select("id,title,type").eq("id",message.conversation_id).maybeSingle(),
      admin.from("conversation_members").select("user_id").eq("conversation_id",message.conversation_id)
    ]);
    if(!conversation||!memberships?.length) return respond({sent:0,reason:"no_recipients"});
    const recipients=[...new Set(memberships.map((m:{user_id:string})=>m.user_id))].filter((id:string)=>id!==senderId);
    if(!recipients.length) return respond({sent:0,reason:"no_recipients"});
    const serviceAccount=JSON.parse(raw), projectId=serviceAccount.project_id;
    if(!projectId) return respond({error:"firebase_project_id_missing"},500);
    if(typeof serviceAccount.private_key!=="string") return respond({error:"firebase_private_key_missing"},500);
    serviceAccount.private_key=serviceAccount.private_key.replaceAll("\\r\\n","\n").replaceAll("\\n","\n").replaceAll("\r\n","\n").trim();
    if(!serviceAccount.private_key.includes("-----BEGIN PRIVATE KEY-----") || !serviceAccount.private_key.includes("-----END PRIVATE KEY-----")) return respond({error:"firebase_private_key_format_invalid"},500);
    const googleAuth=new GoogleAuth({credentials:serviceAccount,scopes:["https://www.googleapis.com/auth/firebase.messaging"]});
    const accessToken=await googleAuth.getAccessToken();
    if(!accessToken) return respond({error:"firebase_auth_failed"},502);
    const isGroup=conversation.type==="group", isChannel=conversation.type==="channel";
    const type=String(message.message_type??"text").toLowerCase(), isMedia=!["text","system"].includes(type);
    const messageBody=String(message.body??"");
    const isLudoInvite=messageBody.startsWith("[[GAPRESAN_LUDO_INVITE]]");
    const isConversationInvite=messageBody.includes("/functions/v1/invite-redirect?code=");
    const preview=isLudoInvite
      ?"دعوت به بازی منچ گپ‌رسان"
      :isConversationInvite
        ?"دعوت به گروه یا کانال گپ‌رسان"
        :isMedia?(type.includes("audio")?"پیام صوتی":"یک رسانه فرستاد"):messageBody;
    const title=String(conversation.title||(isGroup?"گروه گپ‌رسان":isChannel?"کانال گپ‌رسان":"پیام جدید"));
    const [{data:prefs},{data:mutes},{data:devices,error:deviceError}]=await Promise.all([
      admin.from("notification_preferences").select("user_id,messages_enabled,groups_enabled,channels_enabled,preview_enabled,sound_enabled").in("user_id",recipients),
      admin.from("chat_mutes").select("user_id,muted_until").eq("conversation_id",message.conversation_id),
      admin.from("push_device_tokens").select("user_id,fcm_token").in("user_id",recipients).eq("is_active",true)
    ]);
    if(deviceError) return respond({error:"device_tokens_lookup_failed"},500);
    const prefByUser=new Map((prefs??[]).map((p:any)=>[p.user_id,p]));
    const muted=new Set((mutes??[]).filter((m:any)=>!m.muted_until||new Date(m.muted_until).getTime()>Date.now()).map((m:any)=>m.user_id));
    let sent=0, failed=0, skipped=0, invalidTokens=0;
    await Promise.all((devices??[]).map(async(device:any)=>{
      const pref:any=prefByUser.get(device.user_id)??{};
      if(muted.has(device.user_id)||(isGroup&&pref.groups_enabled===false)||(isChannel&&pref.channels_enabled===false)||(!isGroup&&!isChannel&&pref.messages_enabled===false)){skipped++;return;}
      const payload={message:{token:device.fcm_token,notification:{title,body:pref.preview_enabled===false?"پیام جدید دریافت کردید":preview},data:{type:"chat_message",message_id:String(message.id),conversation_id:String(message.conversation_id),sender_id:senderId,channel_id:isChannel?"channel_messages":isGroup?"group_messages":"direct_messages"},android:{priority:"HIGH",notification:{channel_id:"high_importance_channel",sound:"default",default_vibrate_timings:true,visibility:"PRIVATE"}}}};
      try {
        const response=await fetch(`https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,{method:"POST",headers:{Authorization:`Bearer ${accessToken}`,"Content-Type":"application/json"},body:JSON.stringify(payload)});
        if(response.ok) {
          sent++;
        } else {
          failed++;
          const responseText=await response.text();
          let fcmError:any={};
          try { fcmError=JSON.parse(responseText)?.error??{}; } catch { /* retain raw response only in local variable */ }
          const status=String(fcmError.status??"").toUpperCase();
          const detail=String(fcmError.message??responseText);
          const invalid=status==="UNREGISTERED" || /NotRegistered|InvalidRegistration|Requested entity was not found/i.test(detail);
          console.error("FCM send failed", { httpStatus:response.status, status, message:detail.slice(0,600), invalidToken:Boolean(invalid) });
          if(invalid) {
            invalidTokens++;
            const {error:deactivateError}=await admin.from("push_device_tokens")
              .update({is_active:false,updated_at:new Date().toISOString()})
              .eq("user_id",device.user_id)
              .eq("fcm_token",device.fcm_token);
            if(deactivateError) console.error("Invalid FCM token deactivation failed", deactivateError.message);
          }
        }
      } catch(sendError) {
        failed++;
        console.error("FCM transport error", String(sendError).slice(0,500));
      }
    }));
    const summary={sent,failed,skipped,invalidTokens,recipients:recipients.length,activeDevices:(devices??[]).length};
    console.info("send-message-push completed", summary);
    return respond(summary);
  } catch(error) { console.error("send-message-push failed",error); return respond({error:"internal_error"},500); }
});