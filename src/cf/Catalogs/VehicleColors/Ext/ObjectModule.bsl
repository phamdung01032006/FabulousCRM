#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Chuẩn hóa tên màu xe và kiểm tra không trùng (VC01).
//
Procedure BeforeWrite(Cancel)

	If DataExchange.Load Then
		Return;
	EndIf;

	NormalizedName = TrimAll(Description);
	If Not ValueIsFilled(NormalizedName) Then
		ShowFieldError("Description", "Vui lòng nhập tên màu xe.");
		Cancel = True;
		Return;
	EndIf;

	Description = NormalizedName;

	Query = New Query;
	Query.Text =
	"SELECT TOP 1
	|	Colors.Ref AS Ref
	|FROM
	|	Catalog.VehicleColors AS Colors
	|WHERE
	|	Colors.Description = &Description
	|	AND Colors.Ref <> &CurrentRef
	|	AND NOT Colors.DeletionMark";
	Query.SetParameter("Description", NormalizedName);
	Query.SetParameter("CurrentRef", Ref);

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		ShowFieldError("Description", StrTemplate("Màu xe '%1' đã tồn tại.", NormalizedName));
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
