&AtClient
Procedure StartTask(Command)
	If Not ValueIsFilled(Object.Ref) Then
		Return;
	EndIf;
	StartTaskAtServer();
EndProcedure

&AtServer
Procedure StartTaskAtServer()
	If CustomerCareService.StartTask(Object.Ref) Then
		Read();
	EndIf;
EndProcedure

&AtClient
Procedure CompleteTask(Command)
	If Not ValueIsFilled(Object.Ref) Then
		Return;
	EndIf;
	CompleteTaskAtServer();
EndProcedure

&AtServer
Procedure CompleteTaskAtServer()
	If CustomerCareService.CompleteTask(Object.Ref, Object.Result) Then
		Read();
	EndIf;
EndProcedure
