#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Kiểm tra tên dòng xe, số chỗ mặc định hợp lệ và chống trùng dòng xe (VM01).
//
Procedure BeforeWrite(Cancel)
	
	If DataExchange.Load Then
		Return;
	EndIf;
	
	NormalizedName = TrimAll(Description);
	If NOT ValueIsFilled(NormalizedName) Then
		ShowFieldError("Description", "Vui lòng nhập tên dòng xe.");
		Cancel = True;
		Return;
	EndIf;
	
	Description = NormalizedName;
	
	If DefaultSeatCount <= 0 Then
		ShowFieldError("DefaultSeatCount", "Số chỗ mặc định (DefaultSeatCount) phải lớn hơn 0.");
		Cancel = True;
		Return;
	EndIf;
	
	Query = New Query;
	Query.Text =
		"SELECT TOP 1
		|	Models.Ref AS Ref
		|FROM
		|	Catalog.VehicleModels AS Models
		|WHERE
		|	Models.Description = &Description
		|	AND Models.Ref <> &CurrentRef
		|	AND NOT Models.DeletionMark";
	Query.SetParameter("Description", NormalizedName);
	Query.SetParameter("CurrentRef", Ref);
	
	Selection = Query.Execute().Select();
	If Selection.Next() Then
		ShowFieldError("Description", StrTemplate("Dòng xe '%1' đã tồn tại.", NormalizedName));
		Cancel = True;
	EndIf;
	
EndProcedure

#EndRegion

#Region Private

Procedure ShowFieldError(FieldName, Text)
	
	Message = New UserMessage;
	Message.Text = Text;
	Message.Field = FieldName;
	Message.SetData(ThisObject);
	Message.Message();
	
EndProcedure

#EndRegion

#EndIf