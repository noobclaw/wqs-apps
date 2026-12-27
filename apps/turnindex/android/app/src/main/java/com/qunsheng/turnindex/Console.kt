package com.qunsheng.turnindex

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.*

val voices:List<Color> @Composable get()=if(palette.surface==Color.White)
    listOf(palette.primary,Color(0xff1e6f78),Color(0xff6e7428),Color(0xff7d3c7a))
    else listOf(palette.primary,Color(0xff55b8c4),Color(0xffbac25e),Color(0xffce85cb))

@Composable fun Slab(body:@Composable ColumnScope.()->Unit) {
    Column(Modifier.fillMaxWidth().background(palette.surface,frame).border(1.dp,palette.outline,frame).padding(15.dp),
        verticalArrangement=Arrangement.spacedBy(10.dp),content=body)
}
@Composable fun Action(label:String,modifier:Modifier=Modifier,filled:Boolean=true,enabled:Boolean=true,click:()->Unit) {
    val bg=if(filled) palette.primary else Color.Transparent
    Box(modifier.fillMaxWidth().heightIn(min=50.dp).alpha(if(enabled) 1f else 0.45f)
        .clip(panel).background(bg).border(1.dp,palette.primary,panel)
        .clickable(enabled=enabled,onClick=click).padding(9.dp),contentAlignment=Alignment.Center) {
        Text(label,color=if(filled) palette.onPrimary else palette.primary,textAlign=TextAlign.Center,
            fontSize=14.sp,lineHeight=19.sp,fontWeight=FontWeight.Bold)
    }
}
@Composable fun Chip(label:String,bg:Color,fg:Color,click:()->Unit) {
    Text(label,Modifier.clip(if(large) panel else CircleShape).background(bg).clickable(onClick=click).padding(horizontal=11.dp,vertical=7.dp),
        fontSize=13.sp,lineHeight=18.sp,color=fg,fontWeight=FontWeight.SemiBold)
}
@Composable fun SpeakerTimelineBar(p:Project) {
    val colors=voices
    val fractions=p.percentages()
    Canvas(Modifier.fillMaxWidth().height(9.dp).clipToBounds().background(palette.surfaceVariant,small)) {
        var x=0f
        p.speakers.forEachIndexed { i,s ->
            val w=size.width*fractions[i]/100
            if(w>0) drawRoundRect(colors[s.color],Offset(x,0f),Size((w-2.dp.toPx()).coerceAtLeast(1f),size.height),androidx.compose.ui.geometry.CornerRadius(6f))
            x+=w
        }
    }
}
@Composable private fun Deck(m:Workbench) {
    val p=m.p
    val accent=palette.primary
    val muted=palette.onSurfaceVariant
    val parts=p.percentages()
    Slab {
        val summary="${p.speakers.size} ${tr(R.string.speakers)} · ${p.turns.size} ${tr(R.string.turns)}"
        val timer=clockText(m.position)+" / "+clockText(p.duration)
        if(stacked) {
            Text(summary,fontWeight=FontWeight.Bold)
            Text(timer,color=accent,fontFamily=FontFamily.Monospace)
        } else Row(verticalAlignment=Alignment.CenterVertically) {
            Text(summary,Modifier.weight(1f),fontSize=14.sp,fontWeight=FontWeight.Bold)
            Text(timer,color=accent,fontFamily=FontFamily.Monospace,fontSize=13.sp)
        }
        SpeakerTimelineBar(p)
        if(large || !p.sample || p.speakers.any { it.name.substringBefore(" ").length>7 }) {
            p.speakers.forEachIndexed { i,s -> Text("● "+s.name+" "+parts[i]+"%",color=voices[s.color],fontSize=13.sp) }
        } else Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween) {
            p.speakers.forEachIndexed { i,s ->
                Text("● "+s.name.substringBefore(" ")+" "+parts[i]+"%",Modifier.weight(1f),color=voices[s.color],fontSize=12.sp,lineHeight=17.sp,fontWeight=FontWeight.SemiBold)
            }
        }
        Canvas(Modifier.fillMaxWidth().height(56.dp).clipToBounds()
            .pointerInput(p.id) { detectTapGestures { m.seek((it.x/size.width*p.duration).toLong()) } }
            .pointerInput(p.id) { detectDragGestures { change,_ -> m.seek((change.position.x/size.width*p.duration).toLong()) } }) {
            val step=size.width/p.wave.size
            val head=size.width*m.position/p.duration
            p.wave.forEachIndexed { i,amp ->
                val h=maxOf(3.dp.toPx(),amp*size.height/100f)
                drawLine(if(i*step<=head) accent else muted.copy(alpha=.75f),Offset(i*step,(size.height-h)/2),
                    Offset(i*step,(size.height+h)/2),step*.68f,StrokeCap.Round)
            }
            drawLine(accent,Offset(head,0f),Offset(head,size.height),2.dp.toPx())
            drawCircle(accent,4.dp.toPx(),Offset(head,4.dp.toPx()))
        }
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.SpaceBetween) {
            Text("${m.speed}×",Modifier.background(palette.surfaceVariant,small).clickable {
                m.speed=if(m.speed>=2f) 1f else m.speed+.5f
                m.configure()
            }.padding(6.dp),fontSize=13.sp,fontWeight=FontWeight.Bold)
            IconButton(onClick={m.seek(m.position-10000)},modifier=Modifier.size(40.dp)) { Icon(Icons.Outlined.Replay10,"−10") }
            IconButton(onClick={m.play()},modifier=Modifier.background(accent,CircleShape)) {
                Icon(if(m.playing) Icons.Outlined.Pause else Icons.Outlined.PlayArrow,
                    tr(if(m.playing) R.string.pause else R.string.play),tint=palette.onPrimary)
            }
            IconButton(onClick={m.seek(m.position+10000)},modifier=Modifier.size(40.dp)) { Icon(Icons.Outlined.Forward10,"+10") }
            IconButton(onClick={m.muted=!m.muted; m.configure()},modifier=Modifier.size(40.dp)) {
                Icon(if(m.muted) Icons.Outlined.VolumeOff else Icons.Outlined.VolumeUp,"♪")
            }
        }
    }
}
@Composable private fun Line(m:Workbench,t:Turn,query:String) {
    val p=m.p
    val person=p.person(t)
    val accent=voices[person.color]
    var names by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf(false) }
    val active=m.playing && m.position in t.startMs until t.endMs
    Column(Modifier.fillMaxWidth().background(if(active) palette.primary.copy(alpha=.12f) else Color.Transparent,panel).padding(8.dp),
        verticalArrangement=Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment=Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) {
                Chip("● "+person.name,accent.copy(alpha=.12f),accent) { names=true }
                DropdownMenu(expanded=names,onDismissRequest={names=false}) {
                    p.speakers.forEach { s -> DropdownMenuItem(text={Text(s.name)},onClick={m.edit(p.change(t.copy(speaker=s.id)));names=false}) }
                }
            }
            Text(t.badge,Modifier.clip(small).background(palette.surfaceVariant).clickable { m.play(t) }.padding(6.dp),
                color=palette.onSurfaceVariant,fontFamily=FontFamily.Monospace,fontSize=13.sp)
            IconButton(onClick={m.edit(p.change(t.copy(pinned=!t.pinned)))}) {
                Icon(if(t.pinned) Icons.Outlined.Star else Icons.Outlined.StarBorder,tr(R.string.star),
                    tint=if(t.pinned) palette.primary else palette.onSurfaceVariant)
            }
        }
        if(editing) {
            OutlinedTextField(t.text,{ m.edit(p.change(t.copy(text=it))) },Modifier.fillMaxWidth(),enabled=!m.running)
            TextButton(onClick={editing=false}) { Text(tr(R.string.done)) }
        } else {
            val i=t.text.indexOf(query,ignoreCase=true)
            val value=if(t.text.isEmpty()) tr(R.string.edit) else t.text
            val highlight=palette.primary.copy(alpha=.22f)
            Text(buildAnnotatedString {
                append(value)
                if(i>=0 && query.isNotEmpty()) addStyle(SpanStyle(background=highlight),i,i+query.length)
            },Modifier.fillMaxWidth().clickable(enabled=!m.running) { editing=true },fontSize=17.sp,lineHeight=24.sp)
        }
    }
    HorizontalDivider(color=palette.outline)
}
@Composable private fun Actions(m:Workbench) {
    if(stacked) {
        Action(tr(R.string.roster),filled=false) { m.page=Page.SPEAKERS }
        Action(tr(R.string.export_title)) { m.page=Page.OUTPUT }
    } else Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
        Action(tr(R.string.roster),Modifier.weight(1f),false) { m.page=Page.SPEAKERS }
        Action(tr(R.string.export_title),Modifier.weight(1f)) { m.page=Page.OUTPUT }
    }
}
@Composable fun Home(m:Workbench) {
    val p=m.p
    val label=tr(R.string.speaker)
    val picker=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> if(uri!=null) m.open(uri,label) }
    var query by remember(p.id) { mutableStateOf("") }
    var stars by remember(p.id) { mutableStateOf(false) }
    var deleting by remember(p.id) { mutableStateOf(false) }
    if(deleting) AlertDialog(onDismissRequest={deleting=false},title={Text(tr(R.string.delete_project))},
        text={Text(p.title)},confirmButton={TextButton(onClick={deleting=false; m.delete(p.id)}) { Text(tr(R.string.remove)) }},
        dismissButton={TextButton(onClick={deleting=false}) { Text(tr(R.string.cancel)) }})
    val filtered=p.turns.filter { (!stars || it.pinned) && (it.text.contains(query,true) || p.person(it).name.contains(query,true)) }
    val stack=stacked
    Column(Modifier.fillMaxSize().padding(horizontal=16.dp),verticalArrangement=Arrangement.spacedBy(8.dp)) {
        LazyColumn(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(12.dp),contentPadding=PaddingValues(vertical=10.dp)) {
            item {
                Row(verticalAlignment=Alignment.CenterVertically) {
                    Text("TurnIndex",Modifier.weight(1f),fontFamily=displayFont,fontSize=if(large) 23.sp else 34.sp,lineHeight=42.sp)
                    IconButton(onClick={m.page=Page.CARD}) { Icon(Icons.Outlined.IosShare,tr(R.string.share),tint=palette.primary) }
                    IconButton(onClick={m.page=Page.SETTINGS}) { Icon(Icons.Outlined.Settings,tr(R.string.settings)) }
                }
            }
            item {
                if(large) {
                    var expanded by remember { mutableStateOf(false) }
                    Box {
                        Chip(p.title+" ▾",palette.onSurface,palette.background) { expanded=true }
                        DropdownMenu(expanded=expanded,onDismissRequest={expanded=false}) {
                            m.state.projects.forEachIndexed { i,project ->
                                DropdownMenuItem(text={Text(project.title)},onClick={m.select(i);expanded=false})
                            }
                        }
                    }
                } else Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(6.dp)) {
                    m.state.projects.forEachIndexed { i,item ->
                        Chip(item.title,if(i==m.index) palette.onSurface else palette.surfaceVariant,
                            if(i==m.index) palette.background else palette.onSurfaceVariant) { m.select(i) }
                    }
                }
            }
            item {
                Chip("+ "+tr(R.string.import_audio),palette.primary.copy(alpha=.11f),palette.primary) {
                    if(!m.running && !m.importing) picker.launch(arrayOf("audio/*","application/x-caf","application/octet-stream"))
                }
                if(!p.complete) TextButton(onClick={if(m.running) m.pause() else m.resume()}) {
                    Text(tr(if(m.running) R.string.pause else R.string.resume)+" "+p.cursor*100/p.frames+"%")
                }
            }
            if(!p.sample) item {
                TextButton(enabled=!m.running && !m.importing,onClick={deleting=true}) {
                    Icon(Icons.Outlined.Delete,null)
                    Text(tr(R.string.delete_project))
                }
            }
            if(p.speechUnavailable) item { Text(tr(R.string.speech_offline),color=palette.onSurfaceVariant) }
            item { Deck(m) }
            item {
                Row(Modifier.background(palette.surfaceVariant,panel).padding(start=8.dp),verticalAlignment=Alignment.CenterVertically) {
                    Icon(Icons.Outlined.Search,null)
                    BasicTextField(query,{query=it},Modifier.weight(1f).padding(6.dp),textStyle=LocalTextStyle.current.copy(color=palette.onSurface),
                        decorationBox={ field ->
                            Box {
                                if(query.isEmpty()) Text(tr(R.string.search),color=palette.onSurfaceVariant)
                                field()
                            }
                        })
                    if(!large) {
                        IconButton(onClick={m.page=Page.SPEAKERS},modifier=Modifier.size(38.dp)) { Icon(Icons.Outlined.People,tr(R.string.speakers)) }
                        IconButton(onClick={m.page=Page.GLOSSARY},modifier=Modifier.size(38.dp)) { Icon(Icons.Outlined.MenuBook,tr(R.string.glossary)) }
                    }
                    IconButton(onClick={stars=!stars}) { Icon(if(stars) Icons.Outlined.Star else Icons.Outlined.StarBorder,tr(R.string.star)) }
                }
            }
            if(!p.sample && p.turns.any { it.text.isEmpty() }) item { Text(tr(R.string.index_info)) }
            if(filtered.isEmpty()) item { Text(tr(R.string.empty)) }
            items(filtered,key={p.id+":"+it.startMs}) { Line(m,it,query) }
            if(stack) item { Column(verticalArrangement=Arrangement.spacedBy(8.dp)) { Actions(m) } }
        }
        if(!stack) { Actions(m); Spacer(Modifier.height(2.dp)) }
    }
}
