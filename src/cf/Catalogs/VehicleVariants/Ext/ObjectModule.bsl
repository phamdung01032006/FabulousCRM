#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Kiểm tra Model bắt buộc và cặp Model + Description không bị trùng (VV01).
//
Procedure BeforeWrite(Cancel)

	If DataExchange.Load Then
		Return;
	EndIf;

	If Not ValueIsFilled(Model) Then
		ShowFieldError("Model", "Vui lòng chọn Dòng xe (Model) cho phiên bản.");
		Cancel = True;
		Return;
	EndIf;

	NormalizedName = TrimAll(Description);
	If Not ValueIsFilled(NormalizedName) Then
		ShowFieldError("Description", "Vui lòng nhập tên phiên bản xe.");
		Cancel = True;
		Return;
	EndIf;

	Description = NormalizedName;

	Query = New Query;
	Query.Text =
	"SELECT TOP 1
	|	Variants.Ref AS Ref
	|FROM
	|	Catalog.VehicleVariants AS Variants
	|WHERE
	|	Variants.Model = &Model
	|	AND Variants.Description = &Description
	|	AND Variants.Ref <> &CurrentRef
	|	AND NOT Variants.DeletionMark";
	Query.SetParameter("Model", Model);
	Query.SetParameter("Description", NormalizedName);
	Query.SetParameter("CurrentRef", Ref);

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		ShowFieldError("Description", StrTemplate(
			"Phiên bản '%1' đã tồn tại trong dòng xe %2.", NormalizedName, String(Model)));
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
