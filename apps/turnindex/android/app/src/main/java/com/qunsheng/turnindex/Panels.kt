package com.qunsheng.turnindex

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Paint
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils

object QuoteCard {
    fun make(p:Project,anonymous:Boolean=true):Bitmap {
        val bitmap=Bitmap.createBitmap(1080,1350,Bitmap.Config.ARGB_8888)
        val canvas=android.graphics.Canvas(bitmap)
        canvas.drawColor(0xfffaf7f2.toInt())
        val colors=intArrayOf(0xffc4511d.toInt(),0xff1e6f78.toInt(),0xff6e7428.toInt(),0xff7d3c7a.toInt())
        val paint=TextPaint(Paint.ANTI_ALIAS_FLAG)
        fun block(text:String,y:Float,size:Float,lines:Int,color:Int,bold:Boolean=false,width:Int=920) {
            paint.color=color
            paint.textSize=size
            paint.typeface=if(bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
            val layout=StaticLayout.Builder.obtain(text,0,text.length,paint,width)
                .setMaxLines(lines).setEllipsize(TextUtils.TruncateAt.END).setIncludePad(false).build()
            canvas.save()
            canvas.translate(80f,y)
            layout.draw(canvas)
            canvas.restore()
        }
        val ink=0xff1c1714.toInt()
        block("TurnIndex",70f,74f,1,colors[0],true)
        block(if(anonymous) clockText(p.duration) else p.title,185f,36f,2,ink)
        block("“"+p.quote(anonymous)+"”",335f,66f,5,ink)
        val parts=p.percentages()
        var x=80f
        p.speakers.forEachIndexed { i,s ->
            paint.color=colors[s.color]
            val through=x+9.2f*parts[i]
            if(through>x) canvas.drawRect(x,830f,through,856f,paint)
            x=through
            val y=905f+i*81f
            block(if(anonymous) p.alias(i) else s.name,y,42f,1,colors[s.color],true,765)
            canvas.drawText(parts[i].toString()+"%",866f,y+42f,paint)
        }
        block("Made with TurnIndex",1210f,38f,1,ink,true)
        return bitmap
    }
}
@Composable fun ShareCard(m:Workbench) {
    val anon=m.state.anonymize
    val bitmap=remember(m.p,anon) { QuoteCard.make(m.p,anon) }
    Row(verticalAlignment=Alignment.CenterVertically) {
        Text(tr(R.string.hide),Modifier.weight(1f))
        Switch(anon,{m.update(m.state.copy(anonymize=it))})
    }
    Box(Modifier.fillMaxWidth(),contentAlignment=Alignment.Center) {
        Image(bitmap.asImageBitmap(),tr(R.string.card),Modifier.widthIn(max=if(m.page==Page.SETTINGS) 180.dp else 338.dp)
            .fillMaxWidth().aspectRatio(.8f).clip(panel).border(1.dp,palette.outline,panel))
    }
    Action(tr(R.string.share)) { m.send("png",bitmap) }
}
private const val privacy="https://bigpump.cc/privacy/"
@Composable private fun Hero(size:Dp) {
    val ctx=LocalContext.current
    val bitmap=remember(ctx) { ctx.assets.open("dial_hero.png").use { requireNotNull(BitmapFactory.decodeStream(it)) } }
    Image(bitmap.asImageBitmap(),null,Modifier.size(size))
}
@Composable private fun Setting(icon:androidx.compose.ui.graphics.vector.ImageVector,label:String,extra:String="",click:()->Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick=click).padding(vertical=9.dp),verticalAlignment=Alignment.CenterVertically,
        horizontalArrangement=Arrangement.spacedBy(12.dp)) {
        Icon(icon,null,tint=palette.primary)
        Column(Modifier.weight(1f)) {
            Text(label,fontWeight=FontWeight.SemiBold)
            if(extra.isNotEmpty()) Text(extra,fontSize=13.sp,lineHeight=19.sp,color=palette.onSurfaceVariant)
        }
        Icon(Icons.Outlined.ChevronRight,null)
    }
}
@Composable fun Settings(activity:MainActivity,m:Workbench) {
    var languages by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().clip(frame).background(Color(0xff211c19)).clickable { m.paywall() }.padding(16.dp),
        verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(14.dp)) {
        Hero(if(large) 58.dp else 84.dp)
        Column(Modifier.weight(1f)) {
            Text("TurnIndex Pro",color=Color.White,fontFamily=displayFont,fontSize=21.sp,lineHeight=28.sp)
            Text(tr(if(m.billing.pro) R.string.saved else R.string.unlimited),color=Color(0xfff1ebe2),fontSize=14.sp,lineHeight=19.sp)
        }
    }
    Slab {
        Box {
            Setting(Icons.Outlined.Language,tr(R.string.language),languageNames[tags.indexOf(m.state.language)]) { languages=true }
            DropdownMenu(expanded=languages,onDismissRequest={languages=false}) {
                tags.forEachIndexed { i,tag ->
                    DropdownMenuItem(text={Text(languageNames[i])},onClick={m.update(m.state.copy(language=tag));languages=false})
                }
            }
        }
        HorizontalDivider(color=palette.outline)
        Setting(Icons.Outlined.Lock,tr(R.string.privacy),"bigpump.cc") { activity.openPage(privacy) }
        HorizontalDivider(color=palette.outline)
        Setting(Icons.Outlined.StarBorder,tr(R.string.rate)) { activity.openStoreListing() }
        HorizontalDivider(color=palette.outline)
        Setting(Icons.Outlined.Email,tr(R.string.support),"lineascription@gmail.com") { activity.openPage("mailto:lineascription@gmail.com") }
    }
    ShareCard(m)
}
@Composable fun Paywall(activity:MainActivity,m:Workbench) {
    Column(Modifier.fillMaxWidth(),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(15.dp)) {
        LaunchedEffect(m.billing) { m.billing.refresh() }
        Hero(126.dp)
        Text("TurnIndex Pro",fontFamily=displayFont,fontSize=32.sp,lineHeight=39.sp,textAlign=TextAlign.Center)
        val price=m.billing.price
        if(m.billing.busy || m.billing.loading) CircularProgressIndicator()
        if(price!=null) Text(price+" "+tr(R.string.once),color=palette.primary,fontSize=21.sp,lineHeight=28.sp,fontWeight=FontWeight.Bold)
        else if(!m.billing.loading) TextButton(onClick={m.billing.refresh()}) { Text(tr(R.string.price_retry)) }
        Slab {
            listOf(Icons.Outlined.AllInclusive to R.string.unlimited,Icons.Outlined.GraphicEq to R.string.resume_info,
                Icons.Outlined.Lock to R.string.private_info).forEach { (icon,id) ->
                Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(14.dp)) {
                    Icon(icon,null,tint=palette.primary)
                    Text(tr(id),fontWeight=FontWeight.SemiBold)
                }
            }
        }
        Action(tr(if(m.billing.pro) R.string.saved else R.string.unlock),enabled=price!=null && !m.billing.loading && !m.billing.busy && !m.billing.pro) { m.billing.unlock(activity) }
        TextButton(enabled=!m.billing.busy,onClick={m.billing.refresh(true)}) { Text(tr(R.string.restore)) }
        Text(tr(R.string.free_export),textAlign=TextAlign.Center)
        TextButton(onClick={activity.openPage(privacy)}) { Text(tr(R.string.privacy)) }
    }
}
@Composable fun Output(m:Workbench) {
    Text(m.p.title,fontFamily=displayFont,fontSize=22.sp,lineHeight=30.sp)
    listOf("txt","md","docx","zip").forEach { f ->
        Action(if(f=="md") "Markdown" else f.uppercase(),filled=false) { m.send(f) }
    }
    Action(tr(R.string.backup)) { m.send("all") }
    Text(tr(R.string.free_export))
    if(!m.billing.pro) Text(tr(R.string.quota)+" · "+clockText(maxOf(0L,1200000-m.state.used)),fontFamily=FontFamily.Monospace)
}
@Composable private fun Person(m:Workbench,s:Speaker,percent:Int) {
    var colors by remember { mutableStateOf(false) }
    var merge by remember { mutableStateOf(false) }
    val color=voices[s.color]
    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)) {
        Box {
            Text(s.name.split(" ").take(2).joinToString(""){it.take(1)},Modifier.clip(CircleShape).background(color.copy(alpha=.13f))
                .clickable { colors=true }.padding(10.dp),color=color,fontSize=14.sp,fontWeight=FontWeight.Bold)
            DropdownMenu(expanded=colors,onDismissRequest={colors=false}) {
                voices.forEachIndexed { i,c -> DropdownMenuItem(text={Text("● "+(i+1),color=c)},onClick={m.edit(m.p.change(s.copy(color=i)));colors=false}) }
            }
        }
        OutlinedTextField(s.name,{m.edit(m.p.change(s.copy(name=it)))},Modifier.weight(1f),textStyle=LocalTextStyle.current.copy(fontSize=15.sp))
        if(!stacked) Text("$percent%",color=color)
    }
    if(m.p.speakers.size>1) Box {
        Chip((if(stacked) "$percent% · " else "")+tr(R.string.merge)+" ▾",palette.surfaceVariant,palette.onSurface) { merge=true }
        DropdownMenu(expanded=merge,onDismissRequest={merge=false}) {
            m.p.speakers.filter { it.id!=s.id }.forEach { target ->
                DropdownMenuItem(text={Text(target.name)},onClick={m.edit(m.p.merge(s.id,target.id));merge=false})
            }
        }
    }
}
@Composable fun Roster(m:Workbench) {
    var wrong by remember { mutableStateOf("") }
    var right by remember { mutableStateOf("") }
    var all by remember { mutableStateOf(false) }
    Text(m.p.title,color=palette.onSurfaceVariant)
    SpeakerTimelineBar(m.p)
    if(m.running) { Text(tr(R.string.resume_info)); return }
    if(m.page==Page.SPEAKERS) {
    Slab {
        val parts=m.p.percentages()
        m.p.speakers.forEachIndexed { i,s ->
            key(s.id) { Person(m,s,parts[i]) }
            if(i<m.p.speakers.lastIndex) HorizontalDivider(color=palette.outline)
        }
    }
    Text(tr(R.string.rename),color=palette.onSurfaceVariant,fontSize=14.sp)
    Text(tr(R.string.glossary),fontFamily=displayFont,fontSize=23.sp,lineHeight=29.sp)
    }
    Slab {
        m.state.rules.forEachIndexed { i,rule ->
            Row(verticalAlignment=Alignment.CenterVertically) {
                Text(rule.wrong,Modifier.weight(1f))
                Text(" → ",color=palette.primary)
                Text(rule.right,Modifier.weight(1f),fontWeight=FontWeight.Bold)
                IconButton(onClick={m.update(m.state.copy(rules=m.state.rules.filterIndexed { j,_ -> i!=j }))}) {
                    Icon(Icons.Outlined.Delete,tr(R.string.remove))
                }
            }
        }
        OutlinedTextField(wrong,{wrong=it},Modifier.fillMaxWidth(),label={Text(tr(R.string.wrong))})
        OutlinedTextField(right,{right=it},Modifier.fillMaxWidth(),label={Text(tr(R.string.right))})
        TextButton(enabled=wrong.isNotBlank() && right.isNotBlank(),onClick={
            m.update(m.state.copy(rules=m.state.rules+Rule(wrong,right)));wrong="";right=""
        }) { Text("+ "+tr(R.string.add_rule)) }
    }
    Row(verticalAlignment=Alignment.CenterVertically) {
        Text(tr(R.string.entire),Modifier.weight(1f))
        Switch(all,{all=it})
    }
    Action(tr(R.string.apply_rules)) { m.update(m.state.applyRules(if(all) null else m.p.id)) }
    if(m.state.undo.isNotEmpty()) Action(tr(R.string.undo),filled=false) { m.update(m.state.restore()) }
}
